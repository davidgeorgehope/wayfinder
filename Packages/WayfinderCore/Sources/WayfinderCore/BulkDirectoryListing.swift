import Darwin
import Foundation

/// One directory entry read with `getattrlistbulk`.
///
/// Sizes come from the kernel attribute buffer. `allocatedSize` is
/// `ATTR_FILE_ALLOCSIZE` / `ATTR_DIR_ALLOCSIZE` (bytes on disk for every fork).
/// `privateSize`, when the volume reports it, is `ATTR_CMNEXT_PRIVATESIZE`:
/// bytes that are not shared with an APFS clone or snapshot. `cloneID` is the
/// data-stream identity used to count a clone family once.
struct BulkDirectoryEntry: Equatable {
    var name: String
    var isDirectory: Bool
    var isSymbolicLink: Bool
    var allocatedSize: Int64
    var logicalSize: Int64
    var privateSize: Int64?
    var linkCount: Int
    var device: UInt64
    var inode: UInt64
    var cloneID: UInt64?
    var cloneRefcount: Int?
}

enum BulkDirectoryError: Error, Equatable {
    case unsupported
    case malformed
    case posix(Int32)
}

/// Lists one directory with `getattrlistbulk` and does not follow symlinks.
///
/// The call returns information about the link itself. A parse failure throws
/// so the scanner can fall back to URL resource values.
enum BulkDirectoryListing {
    static func list(url: URL, isCancelled: (() -> Bool)? = nil) throws -> [BulkDirectoryEntry] {
        var bufferSize = 64 * 1024
        var last: BulkDirectoryError = .unsupported
        for _ in 0..<4 {
            do {
                return try read(url: url, bufferSize: bufferSize, isCancelled: isCancelled)
            } catch let error as BulkDirectoryError {
                last = error
                if case .malformed = error, bufferSize < 1024 * 1024 {
                    bufferSize *= 2
                    continue
                }
                throw error
            }
        }
        throw last
    }

    private static func read(url: URL, bufferSize: Int, isCancelled: (() -> Bool)?) throws -> [BulkDirectoryEntry] {
        let fd = try openDirectory(url)
        defer { Darwin.close(fd) }
        var attributes = attrlist()
        attributes.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attributes.commonattr = attrgroup_t(Self.mask(
            Self.u32(ATTR_CMN_RETURNED_ATTRS),
            Self.u32(ATTR_CMN_NAME),
            Self.u32(ATTR_CMN_DEVID),
            Self.u32(ATTR_CMN_OBJTYPE),
            Self.u32(ATTR_CMN_FILEID)
        ))
        attributes.dirattr = attrgroup_t(Self.u32(ATTR_DIR_ALLOCSIZE))
        attributes.fileattr = attrgroup_t(Self.mask(
            Self.u32(ATTR_FILE_LINKCOUNT),
            Self.u32(ATTR_FILE_ALLOCSIZE),
            Self.u32(ATTR_FILE_DATALENGTH)
        ))
        attributes.forkattr = attrgroup_t(extendedForkMask)

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
        defer { buffer.deallocate() }
        var entries: [BulkDirectoryEntry] = []
        let options = UInt64(FSOPT_ATTR_CMN_EXTENDED) | UInt64(FSOPT_RETURN_REALDEV)
        while true {
            if isCancelled?() == true {
                throw BulkDirectoryError.posix(EINTR)
            }
            let count = getattrlistbulk(fd, &attributes, buffer, bufferSize, options)
            if count < 0 {
                throw mapErrno(errno)
            }
            if count == 0 { break }
            let bytes = UnsafeRawBufferPointer(start: buffer, count: bufferSize)
            var offset = 0
            for _ in 0..<Int(count) {
                guard offset + 4 <= bytes.count else { throw BulkDirectoryError.malformed }
                let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                guard length >= 4, offset + length <= bytes.count else { throw BulkDirectoryError.malformed }
                let record = UnsafeRawBufferPointer(rebasing: bytes[offset..<(offset + length)])
                if let entry = try parse(record) {
                    entries.append(entry)
                }
                offset += length
            }
        }
        return entries
    }

    private static func openDirectory(_ url: URL) throws -> Int32 {
        let fd: Int32 = url.withUnsafeFileSystemRepresentation { pointer in
            guard let pointer else { return -1 }
            return Darwin.open(pointer, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        }
        if fd < 0 { throw mapErrno(errno) }
        return fd
    }

    private static func mapErrno(_ code: Int32) -> BulkDirectoryError {
        if code == ENOTSUP || code == EINVAL || code == ENOSYS || code == EOPNOTSUPP || code == ERANGE {
            return code == ERANGE ? .malformed : .unsupported
        }
        return .posix(code)
    }

    /// Attribute constants are imported as a mix of `Int32` and `UInt32`.
    private static func u32<T: BinaryInteger>(_ value: T) -> UInt32 {
        UInt32(truncatingIfNeeded: value)
    }

    private static func mask(_ bits: UInt32...) -> UInt32 {
        bits.reduce(0, |)
    }

    /// Extended common attributes are requested through `forkattr` when
    /// `FSOPT_ATTR_CMN_EXTENDED` is set. Bits match `<sys/attr.h>`.
    private static var extendedForkMask: UInt32 {
        privateSizeBit | cloneIDBit | cloneRefcountBit
    }

    private static let privateSizeBit: UInt32 = 0x0000_0008
    private static let cloneIDBit: UInt32 = 0x0000_0100
    private static let cloneRefcountBit: UInt32 = 0x0000_1000
    private static let typeDirectory: UInt32 = 2
    private static let typeSymbolicLink: UInt32 = 5

    private static func parse(_ record: UnsafeRawBufferPointer) throws -> BulkDirectoryEntry? {
        var cursor = Cursor(record: record, offset: 4)
        let common = try cursor.read(UInt32.self)
        let volume = try cursor.read(UInt32.self)
        let directory = try cursor.read(UInt32.self)
        let file = try cursor.read(UInt32.self)
        let fork = try cursor.read(UInt32.self)
        if volume != 0 { throw BulkDirectoryError.malformed }

        let knownCommon = Self.mask(
            Self.u32(ATTR_CMN_RETURNED_ATTRS),
            Self.u32(ATTR_CMN_NAME),
            Self.u32(ATTR_CMN_DEVID),
            Self.u32(ATTR_CMN_OBJTYPE),
            Self.u32(ATTR_CMN_FILEID)
        )
        let knownDirectory = Self.u32(ATTR_DIR_ALLOCSIZE)
        let knownFile = Self.mask(
            Self.u32(ATTR_FILE_LINKCOUNT),
            Self.u32(ATTR_FILE_ALLOCSIZE),
            Self.u32(ATTR_FILE_DATALENGTH)
        )
        let knownFork = extendedForkMask
        if common & ~knownCommon != 0 || directory & ~knownDirectory != 0 || file & ~knownFile != 0 || fork & ~knownFork != 0 {
            throw BulkDirectoryError.malformed
        }

        guard common & Self.u32(ATTR_CMN_NAME) != 0 else { throw BulkDirectoryError.malformed }
        let name = try cursor.readName()
        if name == "." || name == ".." { return nil }
        if name.isEmpty || name.contains("/") || name.contains("\0") {
            throw BulkDirectoryError.malformed
        }

        var device: UInt64 = 0
        if common & Self.u32(ATTR_CMN_DEVID) != 0 {
            let raw = try cursor.read(Int32.self)
            device = UInt64(bitPattern: Int64(raw))
        }
        var objectType: UInt32 = 0
        if common & Self.u32(ATTR_CMN_OBJTYPE) != 0 {
            objectType = try cursor.read(UInt32.self)
        }
        var inode: UInt64 = 0
        if common & Self.u32(ATTR_CMN_FILEID) != 0 {
            inode = try cursor.read(UInt64.self)
        }

        var allocated: Int64 = 0
        var logical: Int64 = 0
        var links = 1
        if directory & Self.u32(ATTR_DIR_ALLOCSIZE) != 0 {
            allocated = try cursor.read(Int64.self)
        }
        if file & Self.u32(ATTR_FILE_LINKCOUNT) != 0 {
            links = max(1, Int(try cursor.read(UInt32.self)))
        }
        if file & Self.u32(ATTR_FILE_ALLOCSIZE) != 0 {
            allocated = try cursor.read(Int64.self)
        }
        if file & Self.u32(ATTR_FILE_DATALENGTH) != 0 {
            logical = try cursor.read(Int64.self)
        }

        var privateSize: Int64?
        var cloneID: UInt64?
        var cloneRefcount: Int?
        if fork & privateSizeBit != 0 {
            privateSize = try cursor.read(Int64.self)
        }
        if fork & cloneIDBit != 0 {
            let value = try cursor.read(UInt64.self)
            if value != 0 { cloneID = value }
        }
        if fork & cloneRefcountBit != 0 {
            cloneRefcount = Int(try cursor.read(UInt32.self))
        }

        let isLink = objectType == typeSymbolicLink
        let isDirectory = objectType == typeDirectory && !isLink
        return BulkDirectoryEntry(
            name: name,
            isDirectory: isDirectory,
            isSymbolicLink: isLink,
            allocatedSize: max(0, allocated),
            logicalSize: max(0, logical),
            privateSize: privateSize.map { max(0, $0) },
            linkCount: links,
            device: device,
            inode: inode,
            cloneID: isDirectory || isLink ? nil : cloneID,
            cloneRefcount: isDirectory || isLink ? nil : cloneRefcount
        )
    }

    private struct Cursor {
        var record: UnsafeRawBufferPointer
        var offset: Int

        mutating func read<T>(_ type: T.Type) throws -> T {
            let size = MemoryLayout<T>.size
            guard offset >= 0, size > 0, offset + size <= record.count else {
                throw BulkDirectoryError.malformed
            }
            let value = record.loadUnaligned(fromByteOffset: offset, as: type)
            offset += size
            return value
        }

        mutating func readName() throws -> String {
            let field = offset
            let relative = Int(try read(Int32.self))
            let length = Int(try read(UInt32.self))
            let start = field + relative
            guard length > 0, start >= 0, start + length <= record.count else {
                throw BulkDirectoryError.malformed
            }
            var count = length
            if record[start + count - 1] == 0 { count -= 1 }
            let bytes = UnsafeRawBufferPointer(rebasing: record[start..<(start + count)])
            return String(decoding: bytes, as: UTF8.self)
        }
    }
}
