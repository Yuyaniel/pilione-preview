import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/grpc/dyn.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/msg.dart';
import 'package:PiliPlus/models/common/dynamic/dynamic_badge_mode.dart';
import 'package:PiliPlus/models/common/home_tab_type.dart';
import 'package:PiliPlus/models/common/msg/msg_unread_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/history/controller.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/services/account_service.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:collection/collection.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class MainController extends GetxController
    with GetSingleTickerProviderStateMixin, AccountMixin {
  @override
  final AccountService accountService = Get.find<AccountService>();

  List<NavigationBarType> navigationBars = <NavigationBarType>[];

  RxDouble? barOffset;
  RxBool? showBottomBar;
  late final bool hideBottomBar;
  late final barHideType = Pref.barHideType;
  bool _preferBottomNav = true;
  bool get useBottomNav => !useSideBar && _preferBottomNav;
  set useBottomNav(bool value) => _preferBottomNav = value;
  late dynamic controller;
  final RxInt selectedIndex = 0.obs;

  /// 主 tab 切页时的内容透明度：1 全显，0 全隐。
  /// 切页在完全透明时发生，页面状态不销毁。
  final RxDouble tabFade = 1.0.obs;
  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  bool _pageCommitted = true;
  int? _pendingPage;
  bool reduceMotion = false;

  final RxInt dynCount = 0.obs;
  late DynamicBadgeMode dynamicBadgeMode;
  late bool checkDynamic = Pref.checkDynamic;
  late int dynamicPeriod = Pref.dynamicPeriod * 60 * 1000;
  late int _lastCheckDynamicAt = 0;
  late bool hasDyn = false;
  late final dynamicController = Get.putOrFind(DynamicsController.new);

  late bool hasHome = false;
  late final homeController = Get.putOrFind(HomeController.new);

  late final disableLikeMsg = Pref.disableLikeMsg;
  late DynamicBadgeMode msgBadgeMode = Pref.msgBadgeMode;
  late Set<MsgUnReadType> msgUnReadTypes = Pref.msgUnReadTypeV2;
  late final RxnString msgUnReadCount = RxnString(null);
  late int lastCheckUnreadAt = 0;

  final enableMYBar = Pref.enableMYBar;
  final floatingNavBar = Pref.floatingNavBar;
  final useSideBar = Pref.useSideBar;
  final hideSideBarLabel = Pref.hideSideBarLabel;
  final mainTabBarView = Pref.mainTabBarView;
  late final optTabletNav = Pref.optTabletNav;

  late bool directExitOnBack = Pref.directExitOnBack;

  static const _period = 5 * 60 * 1000;
  late int _lastSelectTime = 0;

  @override
  void onInit() {
    super.onInit();
    if (Pref.autoUpdate) {
      Update.checkUpdate();
    }

    setNavBarConfig();

    controller = mainTabBarView
        ? TabController(
            vsync: this,
            initialIndex: selectedIndex.value,
            length: navigationBars.length,
          )
        : PageController(initialPage: selectedIndex.value);

    // Lume SoftFade 切页：淡出 85ms → 透明处切页 → 淡入 145ms。
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 230),
    );
    _fadeAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1, end: 0).chain(
          CurveTween(curve: Curves.fastOutSlowIn),
        ),
        weight: 85,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0, end: 1).chain(
          CurveTween(curve: Curves.fastOutSlowIn),
        ),
        weight: 145,
      ),
    ]).animate(_fadeController);
    // 淡出结束（控制器进度 85/230）时切页，此刻内容完全透明。
    const fadeOutEnd = 85 / 230;
    _fadeController.addListener(() {
      if (!_pageCommitted && _fadeController.value >= fadeOutEnd) {
        _pageCommitted = true;
        final page = _pendingPage;
        if (page != null) _commitPage(page);
      }
      tabFade.value = _fadeAnimation.value;
    });
    _fadeController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        tabFade.value = 1;
      }
    });

    hideBottomBar =
        !useSideBar && navigationBars.length > 1 && Pref.hideBottomBar;
    if (hideBottomBar) {
      switch (barHideType) {
        case .instant:
          showBottomBar = RxBool(true);
        case .sync:
          barOffset ??= RxDouble(0.0);
      }
    }

    dynamicBadgeMode = Pref.dynamicBadgeMode;

    hasDyn = navigationBars.contains(NavigationBarType.dynamics);
    if (dynamicBadgeMode != DynamicBadgeMode.hidden) {
      if (hasDyn && navigationBars[selectedIndex.value] != .dynamics) {
        if (checkDynamic) {
          _lastCheckDynamicAt = DateTime.now().millisecondsSinceEpoch;
        }
        getUnreadDynamic();
      }
    }

    hasHome = navigationBars.contains(NavigationBarType.home);
    if (msgBadgeMode != DynamicBadgeMode.hidden) {
      if (hasHome) {
        lastCheckUnreadAt = DateTime.now().millisecondsSinceEpoch;
        queryUnreadMsg();
      }
    }
  }

  Future<int> _msgUnread() async {
    if (msgUnReadTypes.contains(MsgUnReadType.pm)) {
      final res = await MsgHttp.msgUnread();
      if (res case Success(:final response)) {
        return response.followUnread +
            response.unfollowUnread +
            response.bizMsgFollowUnread +
            response.bizMsgUnfollowUnread +
            response.unfollowPushMsg +
            response.customUnread;
      }
    }
    return 0;
  }

  Future<int> _msgFeedUnread() async {
    int count = 0;
    final remainTypes = Set<MsgUnReadType>.from(msgUnReadTypes)
      ..remove(MsgUnReadType.pm);
    if (remainTypes.isNotEmpty) {
      final res = await MsgHttp.msgFeedUnread();
      if (res case Success(:final response)) {
        for (final item in remainTypes) {
          switch (item) {
            case MsgUnReadType.pm:
              break;
            case MsgUnReadType.reply:
              count += response.reply;
              break;
            case MsgUnReadType.at:
              count += response.at;
              break;
            case MsgUnReadType.like:
              if (!disableLikeMsg) count += response.like;
              break;
            case MsgUnReadType.sysMsg:
              count += response.sysMsg;
              break;
          }
        }
      }
    }
    return count;
  }

  void clearUnreadMsg() {
    msgUnReadCount.value = null;
  }

  Future<void> queryUnreadMsg([bool isChangeType = false]) async {
    if (!accountService.isLogin.value ||
        !hasHome ||
        msgUnReadTypes.isEmpty ||
        msgBadgeMode == DynamicBadgeMode.hidden) {
      clearUnreadMsg();
      return;
    }

    final res = await Future.wait([_msgUnread(), _msgFeedUnread()]);

    final count = res.sum;

    final countStr = count == 0
        ? null
        : count > 99
        ? '99+'
        : count.toString();
    if (msgUnReadCount.value == countStr) {
      if (isChangeType) {
        msgUnReadCount.refresh();
      }
    } else {
      msgUnReadCount.value = countStr;
    }
  }

  void getUnreadDynamic() {
    if (!accountService.isLogin.value || !hasDyn) {
      return;
    }
    DynGrpc.dynRed().then((res) {
      if (res != null) {
        setDynCount(res);
      }
    });
  }

  void setDynCount([int count = 0]) {
    if (!hasDyn) return;
    dynCount.value = count;
  }

  void checkUnreadDynamic() {
    if (!hasDyn ||
        !accountService.isLogin.value ||
        dynamicBadgeMode == DynamicBadgeMode.hidden ||
        !checkDynamic) {
      return;
    }
    int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastCheckDynamicAt >= dynamicPeriod) {
      _lastCheckDynamicAt = now;
      getUnreadDynamic();
    }
  }

  void setNavBarConfig() {
    List<int>? navBarSort =
        (GStorage.setting.get(SettingBoxKey.navBarSort) as List?)?.fromCast();
    late final List<NavigationBarType> navigationBars;
    if (navBarSort == null || navBarSort.isEmpty) {
      navigationBars = NavigationBarType.values;
    } else {
      // 边界过滤：未来枚举值被删除时，旧存储里的越界索引不能炸启动
      final bars = navBarSort
          .where((i) => i >= 0 && i < NavigationBarType.values.length)
          .map(NavigationBarType.values.elementAt)
          .toList();
      navigationBars = bars.isNotEmpty ? bars : NavigationBarType.values;
    }
    this.navigationBars = navigationBars;
    final defPage = Pref.defaultHomePage;
    selectedIndex.value = math.max(0, navigationBars.indexOf(defPage));
  }

  void checkDefaultSearch([bool shouldCheck = false]) {
    if (hasHome && homeController.enableSearchWord) {
      if (shouldCheck &&
          navigationBars[selectedIndex.value] != NavigationBarType.home) {
        return;
      }
      int now = DateTime.now().millisecondsSinceEpoch;
      if (now - homeController.lateCheckSearchAt >= _period) {
        homeController
          ..lateCheckSearchAt = now
          ..querySearchDefault();
      }
    }
  }

  void checkUnread([bool shouldCheck = false]) {
    if (accountService.isLogin.value &&
        hasHome &&
        msgBadgeMode != DynamicBadgeMode.hidden) {
      if (shouldCheck &&
          navigationBars[selectedIndex.value] != NavigationBarType.home) {
        return;
      }
      int now = DateTime.now().millisecondsSinceEpoch;
      if (now - lastCheckUnreadAt >= _period) {
        lastCheckUnreadAt = now;
        queryUnreadMsg();
      }
    }
  }

  /// 底栏/侧栏没有「我的」标签时，点头像改为在内容区**内联**展示「我的」页。
  /// 之前这里用的是 Get.to 全屏 push，会盖住平板常驻侧栏，
  /// 与「点我的标签」的体验不一致。
  final RxBool showMineInline = false.obs;

  void toMinePage() {
    // 不缓存索引：user 可能在 Navbar 编辑里增删「我的」，缓存会失效
    final mineIndex = navigationBars.indexOf(NavigationBarType.mine);
    if (mineIndex != -1) {
      showMineInline.value = false;
      setIndex(mineIndex);
    } else {
      showMineInline.value = true;
    }
  }

  void setIndex(int value) {
    feedBack();
    // 记录本次点击前是否正处于「内联我的」临时页。
    // 侧栏/底栏隐藏「我的」时，点头像只置 showMineInline，selectedIndex 仍停在原标签，
    // 若不留这个标记，紧接着点原标签会被误判成「重复点击当前标签」而触发回顶/刷新。
    final wasMineInline = showMineInline.value;
    // 切到任意标签页时退出「内联我的」临时页
    showMineInline.value = false;

    final currentNav = navigationBars[value];
    if (value != selectedIndex.value) {
      selectedIndex.value = value;
      if (reduceMotion) {
        _commitPage(value);
      } else {
        // 淡出 → 透明处切页 → 淡入，页面状态全程保留。
        _pendingPage = value;
        _pageCommitted = false;
        _fadeController
          ..reset()
          ..forward();
      }
      if (currentNav == NavigationBarType.home) {
        checkDefaultSearch();
        checkUnread();
      } else if (currentNav == NavigationBarType.dynamics) {
        setDynCount();
      }
    } else if (wasMineInline) {
      // 从「内联我的」返回当前标签：只关闭临时页，不是重复点击当前标签，
      // 不做回顶/刷新，当前页的列表数据与滚动位置原样保留。
      return;
    } else {
      if (Pref.enableCurrentPageRefresh) {
        _refreshCurrentNav(currentNav);
      } else {
        _toTopOrRefreshCurrentNav(currentNav);
      }
    }
  }

  /// 真正把内容页切到目标 tab。由淡出动画在透明点回调，
  /// 或减少动态效果时立即执行。
  void _commitPage(int value) {
    if (mainTabBarView) {
      controller.index = value;
    } else {
      controller.jumpToPage(value);
    }
  }

  void _toTopOrRefreshCurrentNav(NavigationBarType currentNav) {
    int now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSelectTime < 500) {
      EasyThrottle.throttle(
        'topOrRefresh',
        const Duration(milliseconds: 500),
        () {
          switch (currentNav) {
            case NavigationBarType.home:
              homeController.showRefresh();
              break;
            case NavigationBarType.dynamics:
              dynamicController.showRefresh();
              break;
            case NavigationBarType.mine:
              Get.putOrFind(MineController.new).onRefresh();
              break;
            case NavigationBarType.history:
              _refreshHistory();
              break;
          }
        },
      );
    } else {
      switch (currentNav) {
        case NavigationBarType.home:
          homeController.toTopOrRefresh();
          break;
        case NavigationBarType.dynamics:
          dynamicController.toTopOrRefresh();
          break;
        case NavigationBarType.mine:
          Get.putOrFind(MineController.new).toTopOrRefresh();
          break;
        case NavigationBarType.history:
          _refreshHistory();
          break;
      }
    }
    _lastSelectTime = now;
  }

  void _refreshCurrentNav(NavigationBarType currentNav) {
    switch (currentNav) {
      case NavigationBarType.home:
        homeController.toTopAndRefresh();
        break;
      case NavigationBarType.dynamics:
        dynamicController.toTopAndRefresh();
        break;
      case NavigationBarType.mine:
        Get.putOrFind(MineController.new).toTopAndRefresh();
        break;
      case NavigationBarType.history:
        _refreshHistory();
        break;
    }
  }

  /// 历史页控制器是 Get.put 带 tag 的，页面还没构建过时忽略即可
  void _refreshHistory() {
    if (Get.isRegistered<HistoryController>(tag: 'all')) {
      Get.find<HistoryController>(tag: 'all').onRefresh();
    }
  }

  void setSearchBar() {
    if (hasHome) {
      homeController.showTopBar?.value = true;
    }
  }

  bool refreshRecommendations() {
    if (navigationBars[selectedIndex.value] == NavigationBarType.home &&
        homeController.tabs[homeController.tabController.index] ==
            HomeTabType.rcmd) {
      homeController.showRefresh();
      return true;
    }
    return false;
  }

  @override
  void onClose() {
    barOffset?.close();
    _fadeController.dispose();
    controller.dispose();
    super.onClose();
  }

  @override
  void onChangeAccount(bool isLogin) {
    if (isLogin) {
      queryUnreadMsg();
      getUnreadDynamic();
    } else {
      setDynCount();
    }
  }
}
