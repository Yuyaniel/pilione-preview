import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiOverlay, DeviceOrientation;

bool _isDesktopFullScreen = false;

void enterDesktopFullScreen({bool inAppFullScreen = false}) {
  if (!inAppFullScreen && !_isDesktopFullScreen) {
    WindowController.instance.window?.isFullScreen = _isDesktopFullScreen =
        true;
  }
}

void exitDesktopFullScreen() {
  if (_isDesktopFullScreen) {
    WindowController.instance.window?.isFullScreen = _isDesktopFullScreen =
        false;
  }
}

List<DeviceOrientation>? _lastOrientation;
Future<void>? _setPreferredOrientations(List<DeviceOrientation> orientations) {
  if (DeviceUtils.isChromeOS) return null;

  if (_lastOrientation == orientations) {
    return null;
  }
  _lastOrientation = orientations;
  return SystemChrome.setPreferredOrientations(orientations);
}

Future<void>? portraitUpMode() {
  return _setPreferredOrientations(const [.portraitUp]);
}

Future<void>? portraitDownMode() {
  return _setPreferredOrientations(const [.portraitDown]);
}

Future<void>? landscapeLeftMode() {
  return _setPreferredOrientations(const [.landscapeLeft]);
}

Future<void>? landscapeRightMode() {
  return _setPreferredOrientations(const [.landscapeRight]);
}

bool _pageOrientationLocked = false;

Future<void>? fullMode() {
  // 横屏适配开启时，普通页面默认跟随重力自由翻转；
  // Android 用原生 FULL_SENSOR 绕过系统“自动旋转”开关的锁定。
  if (Platform.isAndroid && Pref.horizontalScreen) {
    if (Pref.disablePageLeftRightFlip) {
      // 固定在当前方向，而不是强制竖屏
      if (_pageOrientationLocked && _lastOrientation == null) {
        return null;
      }
      _pageOrientationLocked = true;
      _lastOrientation = null;
      return Utils.channel
          .invokeMethod<void>('lockCurrentOrientation')
          .then<void>((_) {}, onError: (_) {});
    }
    _pageOrientationLocked = false;
    if (_lastOrientation == _allOrientations) {
      return null;
    }
    _lastOrientation = _allOrientations;
    return Utils.channel
        .invokeMethod<void>('setFullSensorOrientation')
        .then<void>((_) {}, onError: (_) {});
  }
  return _setPreferredOrientations(_allOrientations);
}

const _allOrientations = [
  DeviceOrientation.portraitUp,
  DeviceOrientation.portraitDown,
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

bool _showSystemBar = true;
bool get showSystemBar_ => _showSystemBar;
Future<void>? hideSystemBar() {
  if (!_showSystemBar) {
    return null;
  }
  _showSystemBar = false;
  return SystemChrome.setEnabledSystemUIMode(.immersiveSticky);
}

//退出全屏显示
Future<void>? showSystemBar() {
  if (_showSystemBar) {
    return null;
  }
  _showSystemBar = true;
  return SystemChrome.setEnabledSystemUIMode(
    Platform.isAndroid && DeviceUtils.sdkInt < 29 ? .manual : .edgeToEdge,
    overlays: SystemUiOverlay.values,
  );
}
