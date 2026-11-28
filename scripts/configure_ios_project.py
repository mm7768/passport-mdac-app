#!/usr/bin/env python3
"""Configure generated Flutter iOS project for unsigned IPA distribution (SideStore/Sideloadly)."""

from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parent.parent
IOS_DIR = ROOT / "ios"
INFO_PLIST = IOS_DIR / "Runner" / "Info.plist"
PBXPROJ = IOS_DIR / "Runner.xcodeproj" / "project.pbxproj"
PODFILE = IOS_DIR / "Podfile"

DISPLAY_NAME = "Passport MDAC Desk"
BUNDLE_ID = "com.mdac.passportapp"
MIN_IOS_DEPLOYMENT_TARGET = (15, 0)


def detect_ios_deployment_target() -> str:
    """Never downgrade below what Flutter's own iOS template or Flutter.podspec requires."""
    best = MIN_IOS_DEPLOYMENT_TARGET
    if PBXPROJ.exists():
        text = PBXPROJ.read_text(encoding="utf-8")
        for m in re.finditer(r"IPHONEOS_DEPLOYMENT_TARGET = ([0-9]+)\.([0-9]+);", text):
            ver = (int(m.group(1)), int(m.group(2)))
            if ver > best:
                best = ver
    flutter_podspec = IOS_DIR / "Flutter" / "Flutter.podspec"
    if flutter_podspec.exists():
        text = flutter_podspec.read_text(encoding="utf-8", errors="ignore")
        for m in re.finditer(r"deployment_target\s*=\s*['\"]([0-9]+)\.([0-9]+)['\"]", text):
            ver = (int(m.group(1)), int(m.group(2)))
            if ver > best:
                best = ver
    target = f"{best[0]}.{best[1]}"
    print(f"Resolved IPHONEOS_DEPLOYMENT_TARGET = {target}")
    return target


def build_default_podfile(ios_target: str) -> str:
    return f"""platform :ios, '{ios_target}'

ENV['COCOAPODS_DISABLE_STATS'] = 'true'

project 'Runner', {{
  'Debug' => :debug,
  'Profile' => :release,
  'Release' => :release,
}}

def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  unless File.exist?(generated_xcode_build_settings_path)
    raise "#{{generated_xcode_build_settings_path}} must exist. If you're running pod install manually, make sure flutter pub get is executed first"
  end

  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT\\=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT not found in #{{generated_xcode_build_settings_path}}. Try deleting Generated.xcconfig, then run flutter pub get"
end

require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)

flutter_ios_podfile_setup

target 'Runner' do
  use_frameworks!

  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  target 'RunnerTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    # MDAC_IOS_BUILD_PATCH
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '{ios_target}'
      config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
    end
  end
end
"""


def configure_info_plist() -> None:
    if not INFO_PLIST.exists():
        raise FileNotFoundError(f"Missing {INFO_PLIST}")

    with INFO_PLIST.open("rb") as f:
        data = plistlib.load(f)

    data["CFBundleDisplayName"] = DISPLAY_NAME
    data["CFBundleName"] = DISPLAY_NAME
    data["NSPhotoLibraryUsageDescription"] = "用于选择护照照片并上传进行 OCR 识别"
    data["NSPhotoLibraryAddUsageDescription"] = "用于保存 MDAC 与 Visit Pass 凭证图片"
    data["NSCameraUsageDescription"] = "用于拍摄护照照片进行 OCR 识别"
    data["UIFileSharingEnabled"] = True
    data["LSSupportsOpeningDocumentsInPlace"] = True
    data["CADisableMinimumFrameDurationOnPhone"] = True

    ats = data.get("NSAppTransportSecurity")
    if not isinstance(ats, dict):
        ats = {}
    ats["NSAllowsArbitraryLoadsInWebContent"] = True
    data["NSAppTransportSecurity"] = ats

    with INFO_PLIST.open("wb") as f:
        plistlib.dump(data, f, sort_keys=False)

    print(f"Updated {INFO_PLIST}")


def configure_pbxproj(ios_target: str) -> None:
    if not PBXPROJ.exists():
        raise FileNotFoundError(f"Missing {PBXPROJ}")

    text = PBXPROJ.read_text(encoding="utf-8")

    text = re.sub(
        r"IPHONEOS_DEPLOYMENT_TARGET = [0-9.]+;",
        f"IPHONEOS_DEPLOYMENT_TARGET = {ios_target};",
        text,
    )

    text = re.sub(
        r"PRODUCT_BUNDLE_IDENTIFIER = [^;]+\.RunnerTests;",
        f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}.RunnerTests;",
        text,
    )
    text = re.sub(
        r"PRODUCT_BUNDLE_IDENTIFIER = (?!com\.mdac\.passportapp\.RunnerTests)[^;]+;",
        f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};",
        text,
    )

    PBXPROJ.write_text(text, encoding="utf-8")
    print(f"Updated {PBXPROJ}")


def configure_podfile(ios_target: str) -> None:
    if not PODFILE.exists():
        PODFILE.write_text(build_default_podfile(ios_target), encoding="utf-8")
        print(f"Created {PODFILE}")
        return

    text = PODFILE.read_text(encoding="utf-8")

    if re.search(r"^\s*#?\s*platform\s+:ios\s*,", text, flags=re.MULTILINE):
        text = re.sub(
            r"^\s*#?\s*platform\s+:ios\s*,.*$",
            f"platform :ios, '{ios_target}'",
            text,
            count=1,
            flags=re.MULTILINE,
        )
    else:
        text = f"platform :ios, '{ios_target}'\n" + text

    patch_marker = "# MDAC_IOS_BUILD_PATCH"
    if patch_marker not in text:
        patch_block = f"""    {patch_marker}
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '{ios_target}'
      config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
    end
"""
        if "flutter_additional_ios_build_settings(target)" in text:
            text = text.replace(
                "flutter_additional_ios_build_settings(target)",
                "flutter_additional_ios_build_settings(target)\n" + patch_block,
                1,
            )
        else:
            text += f"""
post_install do |installer|
  installer.pods_project.targets.each do |target|
{patch_block}  end
end
"""

    PODFILE.write_text(text, encoding="utf-8")
    print(f"Updated {PODFILE}")


def main() -> None:
    ios_target = detect_ios_deployment_target()
    configure_info_plist()
    configure_pbxproj(ios_target)
    configure_podfile(ios_target)


if __name__ == "__main__":
    main()
