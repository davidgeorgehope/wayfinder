#!/usr/bin/env python3
"""Write a deterministic Wayfinder.xcodeproj. project.yml documents the same targets."""

import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT = ROOT / "Wayfinder.xcodeproj"


def xid(seed: str) -> str:
    return hashlib.md5(seed.encode()).hexdigest()[:24].upper()


def q(value: str) -> str:
    if value == "":
        return '""'
    if all(ch.isalnum() or ch in "._/-$" for ch in value) and not value.startswith("$"):
        return value
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def main():
    app_sources = sorted((ROOT / "WayfinderApp" / "Sources").glob("*.swift"))
    ui_sources = sorted((ROOT / "WayfinderUITests").glob("*.swift"))
    core_tests = sorted((ROOT / "Packages/WayfinderCore/Tests/WayfinderCoreTests").glob("*.swift"))
    if not app_sources or not ui_sources or not core_tests:
        raise SystemExit("missing sources")

    app_target = xid("target:WayfinderApp")
    unit_target = xid("target:WayfinderCoreTests")
    ui_target = xid("target:WayfinderUITests")
    project_id = xid("project")
    main_group = xid("group:main")
    app_group = xid("group:WayfinderApp")
    app_sources_group = xid("group:WayfinderApp/Sources")
    ui_group = xid("group:WayfinderUITests")
    unit_group = xid("group:WayfinderCoreTests")
    products_group = xid("group:Products")
    package_ref = xid("package:WayfinderCore")
    app_product_dep = xid("productdep:app")
    unit_product_dep = xid("productdep:unit")

    app_product = xid("product:Wayfinder.app")
    unit_product = xid("product:WayfinderCoreTests.xctest")
    ui_product = xid("product:WayfinderUITests.xctest")

    app_sources_phase = xid("phase:app:sources")
    app_frameworks_phase = xid("phase:app:frameworks")
    app_resources_phase = xid("phase:app:resources")
    unit_sources_phase = xid("phase:unit:sources")
    unit_frameworks_phase = xid("phase:unit:frameworks")
    ui_sources_phase = xid("phase:ui:sources")
    ui_frameworks_phase = xid("phase:ui:frameworks")
    ui_dependency = xid("dependency:ui")
    ui_proxy = xid("proxy:ui")

    project_configs = xid("configlist:project")
    app_configs = xid("configlist:app")
    unit_configs = xid("configlist:unit")
    ui_configs = xid("configlist:ui")
    project_debug = xid("config:project:Debug")
    project_release = xid("config:project:Release")
    app_debug = xid("config:app:Debug")
    app_release = xid("config:app:Release")
    unit_debug = xid("config:unit:Debug")
    unit_release = xid("config:unit:Release")
    ui_debug = xid("config:ui:Debug")
    ui_release = xid("config:ui:Release")

    def file_ref(seed):
        return xid(f"fileref:{seed}")

    def build_ref(seed):
        return xid(f"build:{seed}")

    app_swift_refs = [(path, file_ref(f"app:{path.name}"), build_ref(f"app:{path.name}")) for path in app_sources]
    ui_swift_refs = [(path, file_ref(f"ui:{path.name}"), build_ref(f"ui:{path.name}")) for path in ui_sources]
    unit_swift_refs = [(path, file_ref(f"unit:{path.name}"), build_ref(f"unit:{path.name}")) for path in core_tests]

    assets_ref = file_ref("assets")
    privacy_ref = file_ref("privacy")
    info_ref = file_ref("info")
    entitlements_ref = file_ref("entitlements")
    assets_build = build_ref("assets")
    privacy_build = build_ref("privacy")
    app_package_build = build_ref("package:app")
    unit_package_build = build_ref("package:unit")

    lines = []
    w = lines.append
    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 56;")
    w("\tobjects = {")
    w("")
    w("/* Begin PBXBuildFile section */")
    for _, _, build in app_swift_refs:
        name = next(path.name for path, ref, b in app_swift_refs if b == build)
        ref = next(ref for path, ref, b in app_swift_refs if b == build)
        w(f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};")
    for _, _, build in unit_swift_refs:
        name = next(path.name for path, ref, b in unit_swift_refs if b == build)
        ref = next(ref for path, ref, b in unit_swift_refs if b == build)
        w(f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};")
    for _, _, build in ui_swift_refs:
        name = next(path.name for path, ref, b in ui_swift_refs if b == build)
        ref = next(ref for path, ref, b in ui_swift_refs if b == build)
        w(f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};")
    w(f"\t\t{assets_build} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref} /* Assets.xcassets */; }};")
    w(f"\t\t{privacy_build} /* PrivacyInfo.xcprivacy in Resources */ = {{isa = PBXBuildFile; fileRef = {privacy_ref} /* PrivacyInfo.xcprivacy */; }};")
    w(f"\t\t{app_package_build} /* WayfinderCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {app_product_dep} /* WayfinderCore */; }};")
    w(f"\t\t{unit_package_build} /* WayfinderCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {unit_product_dep} /* WayfinderCore */; }};")
    w("/* End PBXBuildFile section */")
    w("")
    w("/* Begin PBXContainerItemProxy section */")
    w(f"\t\t{ui_proxy} /* PBXContainerItemProxy */ = {{")
    w("\t\t\tisa = PBXContainerItemProxy;")
    w(f"\t\t\tcontainerPortal = {project_id} /* Project object */;")
    w("\t\t\tproxyType = 1;")
    w(f"\t\t\tremoteGlobalIDString = {app_target};")
    w("\t\t\tremoteInfo = WayfinderApp;")
    w("\t\t};")
    w("/* End PBXContainerItemProxy section */")
    w("")
    w("/* Begin PBXFileReference section */")
    for path, ref, _ in app_swift_refs + ui_swift_refs + unit_swift_refs:
        w(f"\t\t{ref} /* {path.name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {path.name}; sourceTree = \"<group>\"; }};")
    w(f"\t\t{assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; }};")
    w(f"\t\t{privacy_ref} /* PrivacyInfo.xcprivacy */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = PrivacyInfo.xcprivacy; sourceTree = \"<group>\"; }};")
    w(f"\t\t{info_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};")
    w(f"\t\t{entitlements_ref} /* WayfinderApp.entitlements */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = WayfinderApp.entitlements; sourceTree = \"<group>\"; }};")
    w(f"\t\t{app_product} /* Wayfinder.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Wayfinder.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    w(f"\t\t{unit_product} /* WayfinderCoreTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = WayfinderCoreTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};")
    w(f"\t\t{ui_product} /* WayfinderUITests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = WayfinderUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};")
    w("/* End PBXFileReference section */")
    w("")
    w("/* Begin PBXFrameworksBuildPhase section */")
    for phase, build, comment in (
        (app_frameworks_phase, app_package_build, "WayfinderApp"),
        (unit_frameworks_phase, unit_package_build, "WayfinderCoreTests"),
    ):
        w(f"\t\t{phase} /* Frameworks */ = {{")
        w("\t\t\tisa = PBXFrameworksBuildPhase;")
        w("\t\t\tbuildActionMask = 2147483647;")
        w("\t\t\tfiles = (")
        w(f"\t\t\t\t{build} /* WayfinderCore in Frameworks */,")
        w("\t\t\t);")
        w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
        w("\t\t};")
    w(f"\t\t{ui_frameworks_phase} /* Frameworks */ = {{")
    w("\t\t\tisa = PBXFrameworksBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXFrameworksBuildPhase section */")
    w("")
    w("/* Begin PBXGroup section */")
    w(f"\t\t{main_group} = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{app_group} /* WayfinderApp */,")
    w(f"\t\t\t\t{unit_group} /* WayfinderCoreTests */,")
    w(f"\t\t\t\t{ui_group} /* WayfinderUITests */,")
    w(f"\t\t\t\t{products_group} /* Products */,")
    w("\t\t\t);")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{app_group} /* WayfinderApp */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{app_sources_group} /* Sources */,")
    w(f"\t\t\t\t{assets_ref} /* Assets.xcassets */,")
    w(f"\t\t\t\t{info_ref} /* Info.plist */,")
    w(f"\t\t\t\t{entitlements_ref} /* WayfinderApp.entitlements */,")
    w(f"\t\t\t\t{privacy_ref} /* PrivacyInfo.xcprivacy */,")
    w("\t\t\t);")
    w("\t\t\tpath = WayfinderApp;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{app_sources_group} /* Sources */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for _, ref, _ in app_swift_refs:
        name = next(path.name for path, r, _ in app_swift_refs if r == ref)
        w(f"\t\t\t\t{ref} /* {name} */,")
    w("\t\t\t);")
    w("\t\t\tpath = Sources;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{unit_group} /* WayfinderCoreTests */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for path, ref, _ in unit_swift_refs:
        w(f"\t\t\t\t{ref} /* {path.name} */,")
    w("\t\t\t);")
    w("\t\t\tpath = Packages/WayfinderCore/Tests/WayfinderCoreTests;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{ui_group} /* WayfinderUITests */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for path, ref, _ in ui_swift_refs:
        w(f"\t\t\t\t{ref} /* {path.name} */,")
    w("\t\t\t);")
    w("\t\t\tpath = WayfinderUITests;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{products_group} /* Products */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{app_product} /* Wayfinder.app */,")
    w(f"\t\t\t\t{unit_product} /* WayfinderCoreTests.xctest */,")
    w(f"\t\t\t\t{ui_product} /* WayfinderUITests.xctest */,")
    w("\t\t\t);")
    w("\t\t\tname = Products;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w("/* End PBXGroup section */")
    w("")
    w("/* Begin PBXNativeTarget section */")
    write_target(
        w,
        app_target,
        "WayfinderApp",
        app_product,
        "Wayfinder.app",
        "com.apple.product-type.application",
        [app_sources_phase, app_frameworks_phase, app_resources_phase],
        [],
        app_product_dep,
        app_configs,
    )
    write_target(
        w,
        unit_target,
        "WayfinderCoreTests",
        unit_product,
        "WayfinderCoreTests.xctest",
        "com.apple.product-type.bundle.unit-test",
        [unit_sources_phase, unit_frameworks_phase],
        [],
        unit_product_dep,
        unit_configs,
    )
    write_target(
        w,
        ui_target,
        "WayfinderUITests",
        ui_product,
        "WayfinderUITests.xctest",
        "com.apple.product-type.bundle.ui-testing",
        [ui_sources_phase, ui_frameworks_phase],
        [ui_dependency],
        None,
        ui_configs,
    )
    w("/* End PBXNativeTarget section */")
    w("")
    w("/* Begin PBXProject section */")
    w(f"\t\t{project_id} /* Project object */ = {{")
    w("\t\t\tisa = PBXProject;")
    w("\t\t\tattributes = {")
    w("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    w("\t\t\t\tLastSwiftUpdateCheck = 1500;")
    w("\t\t\t\tLastUpgradeCheck = 1500;")
    w("\t\t\t\tTargetAttributes = {")
    w(f"\t\t\t\t\t{app_target} = {{")
    w("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
    w("\t\t\t\t\t\tSystemCapabilities = {")
    w("\t\t\t\t\t\t\tcom.apple.Sandbox = {")
    w("\t\t\t\t\t\t\t\tenabled = 1;")
    w("\t\t\t\t\t\t\t};")
    w("\t\t\t\t\t\t};")
    w("\t\t\t\t\t};")
    w("\t\t\t\t};")
    w("\t\t\t};")
    w(f"\t\t\tbuildConfigurationList = {project_configs} /* Build configuration list for PBXProject \"Wayfinder\" */;")
    w("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    w("\t\t\tdevelopmentRegion = en;")
    w("\t\t\thasScannedForEncodings = 0;")
    w("\t\t\tknownRegions = (")
    w("\t\t\t\ten,")
    w("\t\t\t\tBase,")
    w("\t\t\t);")
    w(f"\t\t\tmainGroup = {main_group};")
    w("\t\t\tpackageReferences = (")
    w(f"\t\t\t\t{package_ref} /* XCLocalSwiftPackageReference \"Packages/WayfinderCore\" */,")
    w("\t\t\t);")
    w(f"\t\t\tproductRefGroup = {products_group} /* Products */;")
    w("\t\t\tprojectDirPath = \"\";")
    w("\t\t\tprojectRoot = \"\";")
    w("\t\t\ttargets = (")
    w(f"\t\t\t\t{app_target} /* WayfinderApp */,")
    w(f"\t\t\t\t{unit_target} /* WayfinderCoreTests */,")
    w(f"\t\t\t\t{ui_target} /* WayfinderUITests */,")
    w("\t\t\t);")
    w("\t\t};")
    w("/* End PBXProject section */")
    w("")
    w("/* Begin PBXResourcesBuildPhase section */")
    w(f"\t\t{app_resources_phase} /* Resources */ = {{")
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w(f"\t\t\t\t{assets_build} /* Assets.xcassets in Resources */,")
    w(f"\t\t\t\t{privacy_build} /* PrivacyInfo.xcprivacy in Resources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXResourcesBuildPhase section */")
    w("")
    w("/* Begin PBXSourcesBuildPhase section */")
    write_sources(w, app_sources_phase, app_swift_refs)
    write_sources(w, unit_sources_phase, unit_swift_refs)
    write_sources(w, ui_sources_phase, ui_swift_refs)
    w("/* End PBXSourcesBuildPhase section */")
    w("")
    w("/* Begin PBXTargetDependency section */")
    w(f"\t\t{ui_dependency} /* PBXTargetDependency */ = {{")
    w("\t\t\tisa = PBXTargetDependency;")
    w(f"\t\t\ttarget = {app_target} /* WayfinderApp */;")
    w(f"\t\t\ttargetProxy = {ui_proxy} /* PBXContainerItemProxy */;")
    w("\t\t};")
    w("/* End PBXTargetDependency section */")
    w("")
    w("/* Begin XCBuildConfiguration section */")
    write_config(w, project_debug, "Debug", project_settings("Debug"))
    write_config(w, project_release, "Release", project_settings("Release"))
    write_config(w, app_debug, "Debug", app_settings())
    write_config(w, app_release, "Release", app_settings())
    write_config(w, unit_debug, "Debug", unit_settings())
    write_config(w, unit_release, "Release", unit_settings())
    write_config(w, ui_debug, "Debug", ui_settings())
    write_config(w, ui_release, "Release", ui_settings())
    w("/* End XCBuildConfiguration section */")
    w("")
    w("/* Begin XCConfigurationList section */")
    write_config_list(w, project_configs, project_debug, project_release, 'PBXProject "Wayfinder"')
    write_config_list(w, app_configs, app_debug, app_release, 'PBXNativeTarget "WayfinderApp"')
    write_config_list(w, unit_configs, unit_debug, unit_release, 'PBXNativeTarget "WayfinderCoreTests"')
    write_config_list(w, ui_configs, ui_debug, ui_release, 'PBXNativeTarget "WayfinderUITests"')
    w("/* End XCConfigurationList section */")
    w("")
    w("/* Begin XCLocalSwiftPackageReference section */")
    w(f"\t\t{package_ref} /* XCLocalSwiftPackageReference \"Packages/WayfinderCore\" */ = {{")
    w("\t\t\tisa = XCLocalSwiftPackageReference;")
    w("\t\t\trelativePath = Packages/WayfinderCore;")
    w("\t\t};")
    w("/* End XCLocalSwiftPackageReference section */")
    w("")
    w("/* Begin XCSwiftPackageProductDependency section */")
    for dep in (app_product_dep, unit_product_dep):
        w(f"\t\t{dep} /* WayfinderCore */ = {{")
        w("\t\t\tisa = XCSwiftPackageProductDependency;")
        w(f"\t\t\tpackage = {package_ref} /* XCLocalSwiftPackageReference \"Packages/WayfinderCore\" */;")
        w("\t\t\tproductName = WayfinderCore;")
        w("\t\t};")
    w("/* End XCSwiftPackageProductDependency section */")
    w("\t};")
    w(f"\trootObject = {project_id} /* Project object */;")
    w("}")

    pbx = PROJECT / "project.pbxproj"
    PROJECT.mkdir(parents=True, exist_ok=True)
    pbx.write_text("\n".join(lines) + "\n")
    write_workspace()
    write_scheme(app_target, unit_target, ui_target)
    print(f"wrote {pbx}")


def write_target(w, target, name, product, product_name, product_type, phases, dependencies, package_dep, configs):
    w(f"\t\t{target} /* {name} */ = {{")
    w("\t\t\tisa = PBXNativeTarget;")
    w(f"\t\t\tbuildConfigurationList = {configs} /* Build configuration list for PBXNativeTarget \"{name}\" */;")
    w("\t\t\tbuildPhases = (")
    for phase in phases:
        w(f"\t\t\t\t{phase},")
    w("\t\t\t);")
    w("\t\t\tbuildRules = (")
    w("\t\t\t);")
    w("\t\t\tdependencies = (")
    for dep in dependencies:
        w(f"\t\t\t\t{dep} /* PBXTargetDependency */,")
    w("\t\t\t);")
    w(f"\t\t\tname = {name};")
    if package_dep:
        w("\t\t\tpackageProductDependencies = (")
        w(f"\t\t\t\t{package_dep} /* WayfinderCore */,")
        w("\t\t\t);")
    else:
        w("\t\t\tpackageProductDependencies = (")
        w("\t\t\t);")
    w(f"\t\t\tproductName = {name};")
    w(f"\t\t\tproductReference = {product} /* {product_name} */;")
    w(f"\t\t\tproductType = \"{product_type}\";")
    w("\t\t};")


def write_sources(w, phase, refs):
    w(f"\t\t{phase} /* Sources */ = {{")
    w("\t\t\tisa = PBXSourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for path, _, build in refs:
        w(f"\t\t\t\t{build} /* {path.name} in Sources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")


def project_settings(config):
    shared = {
        "MACOSX_DEPLOYMENT_TARGET": "14.0",
        "SDKROOT": "macosx",
        "SWIFT_VERSION": "5.0",
        "CODE_SIGNING_REQUIRED": "YES",
        "CODE_SIGNING_ALLOWED": "YES",
        "CLANG_ENABLE_MODULES": "YES",
        "ENABLE_USER_SCRIPT_SANDBOXING": "NO",
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "COPY_PHASE_STRIP": "NO",
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "GCC_DYNAMIC_NO_PIC": "NO",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "ONLY_ACTIVE_ARCH": "YES",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
        "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"',
        "ENABLE_TESTABILITY": "YES",
        "ENABLE_NS_ASSERTIONS": "YES",
        "CODE_SIGN_STYLE": "Manual",
        "CODE_SIGN_IDENTITY": '"-"',
        "ENABLE_HARDENED_RUNTIME": "NO",
    }
    if config == "Release":
        shared.update({
            "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"',
            "COPY_PHASE_STRIP": "YES",
            "GCC_OPTIMIZATION_LEVEL": "s",
            "MTL_ENABLE_DEBUG_INFO": "NO",
            "ONLY_ACTIVE_ARCH": "NO",
            "SWIFT_COMPILATION_MODE": "wholemodule",
            "SWIFT_OPTIMIZATION_LEVEL": '"-O"',
            "ENABLE_NS_ASSERTIONS": "NO",
            "CODE_SIGN_STYLE": "Automatic",
            "CODE_SIGN_IDENTITY": '"Apple Development"',
            "DEVELOPMENT_TEAM": "TEAMIDPLACEHOLDER",
            "ENABLE_HARDENED_RUNTIME": "YES",
            "CODE_SIGN_INJECT_BASE_ENTITLEMENTS": "NO",
        })
        shared.pop("SWIFT_ACTIVE_COMPILATION_CONDITIONS", None)
        shared.pop("ENABLE_TESTABILITY", None)
    return shared


def app_settings():
    return {
        "PRODUCT_NAME": "Wayfinder",
        "PRODUCT_BUNDLE_IDENTIFIER": "app.wayfinder.macos",
        "PRODUCT_MODULE_NAME": "WayfinderApp",
        "INFOPLIST_FILE": "WayfinderApp/Info.plist",
        "GENERATE_INFOPLIST_FILE": "NO",
        "CODE_SIGN_ENTITLEMENTS": "WayfinderApp/WayfinderApp.entitlements",
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "COMBINE_HIDPI_IMAGES": "YES",
        "MARKETING_VERSION": "0.1.0",
        "CURRENT_PROJECT_VERSION": "1",
        "ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES": "YES",
        "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/../Frameworks"',
        "SUPPORTED_PLATFORMS": "macosx",
        "SUPPORTS_MACCATALYST": "NO",
    }


def unit_settings():
    return {
        "PRODUCT_NAME": "WayfinderCoreTests",
        "PRODUCT_BUNDLE_IDENTIFIER": "app.wayfinder.coretests",
        "GENERATE_INFOPLIST_FILE": "YES",
        "TEST_HOST": '""',
        "BUNDLE_LOADER": '""',
        "CODE_SIGN_ENTITLEMENTS": '""',
        "ENABLE_TESTING_SEARCH_PATHS": "YES",
        "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @loader_path/../Frameworks @loader_path/Frameworks $(TOOLCHAIN_DIR)/usr/lib/swift/macosx"',
        "SUPPORTED_PLATFORMS": "macosx",
    }


def ui_settings():
    return {
        "PRODUCT_NAME": "WayfinderUITests",
        "PRODUCT_BUNDLE_IDENTIFIER": "app.wayfinder.uitests",
        "GENERATE_INFOPLIST_FILE": "YES",
        "TEST_TARGET_NAME": "WayfinderApp",
        "LD_RUNPATH_SEARCH_PATHS": '"$(inherited) @executable_path/../Frameworks @loader_path/../Frameworks"',
        "SUPPORTED_PLATFORMS": "macosx",
    }


def write_config(w, config_id, name, settings):
    w(f"\t\t{config_id} /* {name} */ = {{")
    w("\t\t\tisa = XCBuildConfiguration;")
    w("\t\t\tbuildSettings = {")
    for key in sorted(settings):
        w(f"\t\t\t\t{key} = {settings[key]};")
    w("\t\t\t};")
    w(f"\t\t\tname = {name};")
    w("\t\t};")


def write_config_list(w, list_id, debug, release, comment):
    w(f"\t\t{list_id} /* Build configuration list for {comment} */ = {{")
    w("\t\t\tisa = XCConfigurationList;")
    w("\t\t\tbuildConfigurations = (")
    w(f"\t\t\t\t{debug} /* Debug */,")
    w(f"\t\t\t\t{release} /* Release */,")
    w("\t\t\t);")
    w("\t\t\tdefaultConfigurationIsVisible = 0;")
    w("\t\t\tdefaultConfigurationName = Release;")
    w("\t\t};")


def write_workspace():
    workspace = PROJECT / "project.xcworkspace"
    workspace.mkdir(parents=True, exist_ok=True)
    (workspace / "contents.xcworkspacedata").write_text(
        """<?xml version="1.0" encoding="UTF-8"?>
<Workspace
   version = "1.0">
   <FileRef
      location = "self:">
   </FileRef>
</Workspace>
"""
    )


def write_scheme(app_target, unit_target, ui_target):
    scheme_dir = PROJECT / "xcshareddata" / "xcschemes"
    scheme_dir.mkdir(parents=True, exist_ok=True)

    def ref(target, name, product):
        return f"""               BlueprintIdentifier = "{target}"
               BuildableName = "{product}"
               BlueprintName = "{name}"
               ReferencedContainer = "container:Wayfinder.xcodeproj\""""

    text = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
{ref(app_target, "WayfinderApp", "Wayfinder.app")}>
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
{ref(unit_target, "WayfinderCoreTests", "WayfinderCoreTests.xctest")}>
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
{ref(ui_target, "WayfinderUITests", "WayfinderUITests.xctest")}>
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO"
            parallelizable = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
{ref(unit_target, "WayfinderCoreTests", "WayfinderCoreTests.xctest")}>
            </BuildableReference>
         </TestableReference>
         <TestableReference
            skipped = "NO"
            parallelizable = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
{ref(ui_target, "WayfinderUITests", "WayfinderUITests.xctest")}>
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
{ref(app_target, "WayfinderApp", "Wayfinder.app")}>
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
{ref(app_target, "WayfinderApp", "Wayfinder.app")}>
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""
    (scheme_dir / "Wayfinder.xcscheme").write_text(text)


if __name__ == "__main__":
    main()
