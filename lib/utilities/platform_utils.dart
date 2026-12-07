import 'dart:io';

bool get isAndroidPlatform => Platform.isAndroid;

bool get isIosPlatform => Platform.isIOS;

/// True on Apple TV. The flutter-tvos engine reports `tvos` as the operating
/// system while keeping `Platform.isIOS` true, so iOS code paths (audio
/// session, AAC-only streams, no APK updates) also apply to tvOS.
bool get isTvosPlatform => Platform.operatingSystem == 'tvos';

bool get isMobilePlatform => isAndroidPlatform || isIosPlatform;

bool get isLinuxPlatform => Platform.isLinux;

bool get isWindowsPlatform => Platform.isWindows;

bool get isDesktopPlatform =>
    Platform.isLinux || Platform.isWindows || Platform.isMacOS;
