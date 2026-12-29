"""Regenerate the dependency-free Xcode project after adding Swift source files."""
import hashlib
import json
import pathlib
import plistlib

ROOT = pathlib.Path(__file__).resolve().parents[1]


def ident(name):
    return hashlib.sha256(name.encode()).hexdigest()[:24].upper()


def quoted(value):
    return json.dumps(str(value))


def write_lf(path, content):
    with path.open("w", encoding="utf-8", newline="\n") as file:
        file.write(content)


def generate():
    objects = []

    def obj(key, value):
        section = value.split("isa = ", 1)[1].split(";", 1)[0]
        objects.append((section, "\t\t%s = { %s };" % (ident(key), value)))
        return ident(key)

    def array(values):
        return "(" + ", ".join(values) + ("," if values else "") + ")"

    def file_ref(path, kind):
        key = "file:" + path
        obj(key, "isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = SOURCE_ROOT;" % (kind, quoted(path)))
        return ident(key)

    def build_file(path):
        key = "build:" + path
        obj(key, "isa = PBXBuildFile; fileRef = %s;" % ident("file:" + path))
        return ident(key)

    app_sources = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "Latch").rglob("*.swift"))
    tests = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "LatchTests").rglob("*.swift"))
    ui_tests = sorted(p.relative_to(ROOT).as_posix() for p in (ROOT / "LatchUITests").rglob("*.swift"))
    resources = [("Latch/Assets.xcassets", "folder.assetcatalog"), ("Latch/PrivacyInfo.xcprivacy", "text.xml")]
    app_refs = [file_ref(p, "sourcecode.swift") for p in app_sources]
    test_refs = [file_ref(p, "sourcecode.swift") for p in tests]
    ui_refs = [file_ref(p, "sourcecode.swift") for p in ui_tests]
    for path, kind in resources:
        app_refs.append(file_ref(path, kind))
    for path in ["Latch/Info.plist", "Latch/Latch.entitlements"]:
        app_refs.append(file_ref(path, "text.plist.xml"))
    app_builds = [build_file(p) for p in app_sources]
    test_builds = [build_file(p) for p in tests]
    ui_builds = [build_file(p) for p in ui_tests]
    resource_builds = [build_file(p) for p, _ in resources]
    obj("product:app", 'isa = PBXFileReference; explicitFileType = wrapper.application; path = Latch.app; sourceTree = BUILT_PRODUCTS_DIR;')
    obj("product:tests", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = LatchTests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
    obj("product:ui", 'isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = LatchUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR;')
    obj("group:ui", 'isa = PBXGroup; name = LatchUITests; children = %s; sourceTree = "<group>";' % array(ui_refs))
    obj("group:app", 'isa = PBXGroup; name = Latch; children = %s; sourceTree = "<group>";' % array(app_refs))
    obj("group:tests", 'isa = PBXGroup; name = LatchTests; children = %s; sourceTree = "<group>";' % array(test_refs))
    obj("group:products", 'isa = PBXGroup; name = Products; children = %s; sourceTree = "<group>";' % array([ident("product:app"), ident("product:tests"), ident("product:ui")]))
    obj("group:root", 'isa = PBXGroup; children = %s; sourceTree = "<group>";' % array([ident("group:app"), ident("group:tests"), ident("group:ui"), ident("group:products")]))
    for name, builds in [("app:sources", app_builds), ("tests:sources", test_builds), ("ui:sources", ui_builds), ("app:resources", resource_builds)]:
        phase = "PBXResourcesBuildPhase" if name.endswith("resources") else "PBXSourcesBuildPhase"
        obj(name, "isa = %s; buildActionMask = 2147483647; files = %s; runOnlyForDeploymentPostprocessing = 0;" % (phase, array(builds)))
    for name in ["app:frameworks", "tests:frameworks", "ui:frameworks"]:
        obj(name, "isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;")
    obj("proxy", "isa = PBXContainerItemProxy; containerPortal = %s; proxyType = 1; remoteGlobalIDString = %s; remoteInfo = Latch;" % (ident("project"), ident("target:app")))
    obj("dependency", "isa = PBXTargetDependency; target = %s; targetProxy = %s;" % (ident("target:app"), ident("proxy")))
    obj("target:app", "isa = PBXNativeTarget; buildConfigurationList = %s; buildPhases = %s; buildRules = (); dependencies = (); name = Latch; productName = Latch; productReference = %s; productType = \"com.apple.product-type.application\";" %
        (ident("configlist:app"), array([ident("app:sources"), ident("app:frameworks"), ident("app:resources")]), ident("product:app")))
    obj("target:tests", "isa = PBXNativeTarget; buildConfigurationList = %s; buildPhases = %s; buildRules = (); dependencies = %s; name = LatchTests; productName = LatchTests; productReference = %s; productType = \"com.apple.product-type.bundle.unit-test\";" %
        (ident("configlist:tests"), array([ident("tests:sources"), ident("tests:frameworks")]), array([ident("dependency")]), ident("product:tests")))

    obj("dependency:ui", "isa = PBXTargetDependency; target = %s; targetProxy = %s;" % (ident("target:app"), ident("proxy")))
    obj("target:ui", "isa = PBXNativeTarget; buildConfigurationList = %s; buildPhases = %s; buildRules = (); dependencies = %s; name = LatchUITests; productName = LatchUITests; productReference = %s; productType = \"com.apple.product-type.bundle.ui-testing\";" %
        (ident("configlist:ui"), array([ident("ui:sources"), ident("ui:frameworks")]), array([ident("dependency:ui")]), ident("product:ui")))

    common = {"SDKROOT": "iphoneos", "IPHONEOS_DEPLOYMENT_TARGET": "26.0", "SWIFT_VERSION": "5.0",
        "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        "SWIFT_STRICT_CONCURRENCY": "targeted", "GCC_C_LANGUAGE_STANDARD": "gnu17"}
    app = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.yourcompany.Latch",
        "CLOUDKIT_CONTAINER_IDENTIFIER": "iCloud.$(PRODUCT_BUNDLE_IDENTIFIER)", "CODE_SIGN_STYLE": "Automatic",
        "CODE_SIGN_ENTITLEMENTS": "Latch/Latch.entitlements", "INFOPLIST_FILE": "Latch/Info.plist",
        "GENERATE_INFOPLIST_FILE": "NO", "TARGETED_DEVICE_FAMILY": "1", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
        "MARKETING_VERSION": "0.2.0", "CURRENT_PROJECT_VERSION": "2", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ENABLE_PREVIEWS": "YES", "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks"}
    test_settings = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.yourcompany.LatchTests",
        "GENERATE_INFOPLIST_FILE": "YES", "CODE_SIGN_STYLE": "Automatic", "TARGETED_DEVICE_FAMILY": "1",
        "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/Latch.app/Latch", "BUNDLE_LOADER": "$(TEST_HOST)"}
    ui_settings = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": "com.yourcompany.LatchUITests",
        "GENERATE_INFOPLIST_FILE": "YES", "CODE_SIGN_STYLE": "Automatic", "TARGETED_DEVICE_FAMILY": "1", "TEST_TARGET_NAME": "Latch"}
    for group, settings in [("project", common), ("app", app), ("tests", test_settings), ("ui", ui_settings)]:
        config_ids = []
        for name in ["Debug", "Release"]:
            values = dict(settings)
            if group == "project":
                values.update({"SWIFT_OPTIMIZATION_LEVEL": "-O" if name == "Release" else "-Onone",
                    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym" if name == "Release" else "dwarf"})
                if name != "Release":
                    values.update({"ENABLE_TESTABILITY": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)"})
            body = " ".join("%s = %s;" % (key, quoted(value)) for key, value in sorted(values.items()))
            config_ids.append(obj("config:%s:%s" % (group, name), "isa = XCBuildConfiguration; buildSettings = { %s }; name = %s;" % (body, name)))
        obj("configlist:" + group, "isa = XCConfigurationList; buildConfigurations = %s; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;" % array(config_ids))

    obj("project", 'isa = PBXProject; attributes = { BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 2700; TargetAttributes = { %s = { CreatedOnToolsVersion = 27.0; SystemCapabilities = { com.apple.NearFieldCommunicationTagReading = { enabled = 1; }; com.apple.iCloud = { enabled = 1; }; }; }; %s = { CreatedOnToolsVersion = 27.0; TestTargetID = %s; }; }; }; buildConfigurationList = %s; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base,); mainGroup = %s; productRefGroup = %s; projectDirPath = ""; projectRoot = ""; targets = %s;' %
        (ident("target:app"), ident("target:tests"), ident("target:app"), ident("configlist:project"), ident("group:root"), ident("group:products"), array([ident("target:app"), ident("target:tests"), ident("target:ui")])))
    project = ROOT / "Latch.xcodeproj"
    project.mkdir(exist_ok=True)
    sections = []
    for section in sorted(set(section for section, _ in objects)):
        entries = [entry for kind, entry in objects if kind == section]
        sections.append("\n/* Begin %s section */\n%s\n/* End %s section */" % (section, "\n".join(entries), section))
    content = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 56;\n\tobjects = {\n" + "\n".join(sections) + "\n\t};\n\trootObject = " + ident("project") + ";\n}\n"
    write_lf(project / "project.pbxproj", content)
    schemes = project / "xcshareddata" / "xcschemes"
    schemes.mkdir(parents=True, exist_ok=True)
    app_ref = '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="%s" BuildableName="Latch.app" BlueprintName="Latch" ReferencedContainer="container:Latch.xcodeproj"/>' % ident("target:app")
    test_ref = '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="%s" BuildableName="LatchTests.xctest" BlueprintName="LatchTests" ReferencedContainer="container:Latch.xcodeproj"/>' % ident("target:tests")
    ui_ref = '<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="%s" BuildableName="LatchUITests.xctest" BlueprintName="LatchUITests" ReferencedContainer="container:Latch.xcodeproj"/>' % ident("target:ui")
    scheme = '''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
<BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">%s</BuildActionEntry>
<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">%s</BuildActionEntry>
<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">%s</BuildActionEntry>
</BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">%s</TestableReference><TestableReference skipped="NO">%s</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">%s</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">%s</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''' % (app_ref, test_ref, ui_ref, test_ref, ui_ref, app_ref, app_ref)
    write_lf(schemes / "Latch.xcscheme", scheme)
    workspace = project / "project.xcworkspace"
    workspace.mkdir(exist_ok=True)
    write_lf(workspace / "contents.xcworkspacedata", '<?xml version="1.0" encoding="UTF-8"?><Workspace version="1.0"><FileRef location="self:"/></Workspace>\n')
    print("Generated Latch.xcodeproj: %d app sources, %d test sources" % (len(app_sources), len(tests)))


if __name__ == "__main__":
    generate()
