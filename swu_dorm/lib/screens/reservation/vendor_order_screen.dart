import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../../providers/locale_provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/order_chat_unread_service.dart';
import '../../utils/swu_subscription_strings.dart';
import 'order_chat_screen.dart';

/// {vendorId}_menu_categories 컬렉션 문서 (구독앱(swu_dorm_s)에서 업체가 관리).
class _MenuCategory {
  final String id;
  final String name;
  final int sortOrder;

  const _MenuCategory({required this.id, required this.name, required this.sortOrder});

  factory _MenuCategory.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return _MenuCategory(
      id: doc.id,
      name: data['name'] ?? '',
      sortOrder: (data['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }
}

/// {vendorId}_menu_categories/{categoryId}/items 서브컬렉션 문서.
class _MenuItem {
  final String id;
  final String categoryId;
  final String name;
  final int price;
  final int sortOrder;

  const _MenuItem({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.price,
    required this.sortOrder,
  });

  factory _MenuItem.fromFirestore(String categoryId, DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return _MenuItem(
      id: doc.id,
      categoryId: categoryId,
      name: data['name'] ?? '',
      price: (data['price'] as num?)?.toInt() ?? 0,
      sortOrder: (data['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }
}

// 7.000000000000001 같은 부동소수점 오차 없이 소수점 1자리까지만 보여준다.
// value는 이미 퍼센트 단위(예: 4.5)로 받는다.
String _formatPercent(double value) {
  final rounded = (value * 10).round() / 10;
  return rounded == rounded.roundToDouble() ? rounded.toInt().toString() : rounded.toStringAsFixed(1);
}

/// SWU구독 제휴 매장(퀴즈노스/추밥/팬도로시 공통) 메뉴 선택/주문 화면.
/// 카테고리와 메뉴(이름/가격)는 구독앱(swu_dorm_s)의 주문메뉴 관리 화면에서 등록한
/// {vendorId}_menu_categories(+ items 서브컬렉션)를 실시간으로 읽어 보여준다.
/// "주문하기"는 top-level `{vendorId}_orders` 컬렉션에 주문을 저장한다
/// (구독앱(swu_dorm_s)에서 해당 업체 계정이 이 컬렉션을 실시간으로 구독해 확인한다).
class VendorOrderScreen extends StatefulWidget {
  final String vendorId;
  final String title;

  const VendorOrderScreen({super.key, required this.vendorId, required this.title});

  @override
  State<VendorOrderScreen> createState() => _VendorOrderScreenState();
}

class _VendorOrderScreenState extends State<VendorOrderScreen> {
  List<_MenuCategory> _categories = [];
  final Map<String, List<_MenuItem>> _itemsByCategory = {};
  bool _categoriesLoaded = false;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _categoriesSub;
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _itemSubs = {};

  int _selectedTab = 0;
  int _selectedCategory = 0;
  final Map<String, int> _quantities = {};
  bool _isSubmitting = false;
  bool _discountUsedToday = false;
  bool _prepareImmediately = false;
  bool _isSubscribed = false;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscriptionSub;
  double _subscriptionDiscountRate = 0.07;
  int _maxDailyDiscount = 2000;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _storeStatusSub;

  String get _menuCategoriesCollection => '${widget.vendorId}_menu_categories';
  String get _ordersCollection => '${widget.vendorId}_orders';

  List<_MenuItem> get _allItems => [
        for (final category in _categories) ...?_itemsByCategory[category.id],
      ];

  @override
  void initState() {
    super.initState();
    _loadTodayDiscountUsed();
    _categoriesSub = FirebaseFirestore.instance
        .collection(_menuCategoriesCollection)
        .orderBy('sortOrder')
        .snapshots()
        .listen(_onCategoriesUpdate);

    final user = Provider.of<AuthProvider>(context, listen: false).currentUser;
    if (user != null) {
      _subscriptionSub = FirebaseFirestore.instance
          .collection('subscriptions')
          .doc(user.uid)
          .snapshots()
          .listen((doc) {
        if (!mounted) return;
        setState(() => _isSubscribed = doc.data()?[widget.vendorId] == true);
      });
    }

    _storeStatusSub = FirebaseFirestore.instance
        .collection('vendor_store_status')
        .doc(widget.vendorId)
        .snapshots()
        .listen((doc) {
      if (!mounted) return;
      final data = doc.data();
      setState(() {
        _subscriptionDiscountRate = (data?['discountRate'] as num?)?.toDouble() ?? 0.07;
        _maxDailyDiscount = (data?['maxDailyDiscount'] as num?)?.toInt() ?? 2000;
      });
    });
  }

  void _onCategoriesUpdate(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final categories = snapshot.docs.map(_MenuCategory.fromFirestore).toList();
    final newIds = categories.map((c) => c.id).toSet();

    for (final id in _itemSubs.keys.toList()) {
      if (!newIds.contains(id)) {
        _itemSubs.remove(id)?.cancel();
        _itemsByCategory.remove(id);
      }
    }

    for (final category in categories) {
      _itemSubs.putIfAbsent(
        category.id,
        () => FirebaseFirestore.instance
            .collection(_menuCategoriesCollection)
            .doc(category.id)
            .collection('items')
            .orderBy('sortOrder')
            .snapshots()
            .listen((itemSnap) {
          if (!mounted) return;
          setState(() {
            _itemsByCategory[category.id] =
                itemSnap.docs.map((doc) => _MenuItem.fromFirestore(category.id, doc)).toList();
          });
        }),
      );
    }

    if (!mounted) return;
    setState(() {
      _categories = categories;
      _categoriesLoaded = true;
      if (_selectedCategory >= _categories.length) _selectedCategory = 0;
    });
  }

  @override
  void dispose() {
    _categoriesSub?.cancel();
    for (final sub in _itemSubs.values) {
      sub.cancel();
    }
    _subscriptionSub?.cancel();
    _storeStatusSub?.cancel();
    super.dispose();
  }

  // 구독 할인은 하루 1회만 적용된다. 오늘 이미 할인 받은 주문이 하나라도 있으면
  // 이후 주문은 (한도가 남아있어도) 할인 없이 정상가로 결제한다.
  // 화면 인스턴스가 재생성되거나(뒤로 갔다 다시 들어오는 경우) 조회가 실패하는 경우에도
  // 중복 할인이 나가지 않도록, 실제 주문 직전에 항상 이 조회로 다시 확인한다.
  // 조회가 실패하면 "이미 사용함"으로 간주해 할인을 막는다(안전 실패).
  // 실패 원인은 디버깅을 위해 호출부에 그대로 던진다(여기서 삼키지 않는다).
  Future<bool> _fetchDiscountUsedToday(String userId) async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final snapshot = await FirebaseFirestore.instance
        .collection(_ordersCollection)
        .where('userId', isEqualTo: userId)
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
        .get();
    return snapshot.docs.any((doc) => ((doc.data()['discountAmount'] as num?)?.toInt() ?? 0) > 0);
  }

  Future<void> _loadTodayDiscountUsed() async {
    final user = Provider.of<AuthProvider>(context, listen: false).currentUser;
    if (user == null) return;
    bool usedToday;
    try {
      usedToday = await _fetchDiscountUsedToday(user.uid);
    } catch (e) {
      usedToday = true;
      // 원인을 화면에서 바로 확인할 수 있도록 보여준다(조용히 숨기면 재현/진단이 불가능해진다).
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('할인 확인 중 오류: $e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => _discountUsedToday = usedToday);
  }

  int _qty(String itemId) => _quantities[itemId] ?? 0;

  void _changeQty(String itemId, int delta) {
    setState(() {
      final next = (_qty(itemId) + delta).clamp(0, 99);
      _quantities[itemId] = next;
    });
  }

  void _removeItem(String itemId) {
    setState(() => _quantities[itemId] = 0);
  }

  void _onPrepareImmediatelyChanged(bool? value, SwuSubscriptionStrings s) {
    final checked = value ?? false;
    setState(() => _prepareImmediately = checked);
    if (checked) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(s.noShowWarningMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.confirm),
            ),
          ],
        ),
      );
    }
  }

  int get _total {
    var sum = 0;
    for (final item in _allItems) {
      sum += item.price * _qty(item.id);
    }
    return sum;
  }

  // 이 화면은 일반 주문이 아니라 구독 주문이라 정상가에서 할인된 금액으로 결제한다.
  // 할인율과 하루 할인 한도는 구독앱 매장관리 화면(vendor_store_status/{vendorId})에서
  // 매장이 직접 설정하며, 위 _storeStatusSub가 실시간으로 반영한다.
  int get _rawDiscount => _isSubscribed ? (_total * _subscriptionDiscountRate).round() : 0;

  int get _appliedDiscount {
    if (_discountUsedToday) return 0;
    return _rawDiscount < _maxDailyDiscount ? _rawDiscount : _maxDailyDiscount;
  }

  int get _discountedTotal => _total - _appliedDiscount;

  String _formatWon(int amount) {
    final digits = amount.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  Future<void> _placeOrder(SwuSubscriptionStrings s) async {
    if (_isSubmitting) return;
    final total = _total;
    if (total == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.selectAtLeastOneItem)),
      );
      return;
    }

    final user = Provider.of<AuthProvider>(context, listen: false).currentUser;
    if (user == null) return;

    setState(() => _isSubmitting = true);
    try {
      // 캐시된 _discountUsedToday는 화면이 오래 떠 있거나 다른 주문 이후 갱신이
      // 누락됐을 수 있으므로, 실제 저장 직전에 Firestore에서 다시 확인한다.
      // 이 조회 자체가 실패해도 주문 전체가 실패해서는 안 되므로(안전 실패로
      // 할인만 막고) 여기서 잡는다.
      bool usedToday;
      try {
        usedToday = await _fetchDiscountUsedToday(user.uid);
      } catch (_) {
        usedToday = true;
      }
      if (usedToday != _discountUsedToday) {
        if (mounted) {
          setState(() => _discountUsedToday = usedToday);
        } else {
          _discountUsedToday = usedToday;
        }
      }

      final appliedDiscount = _appliedDiscount;
      final discountedTotal = _discountedTotal;

      final orderedItems = [
        for (final item in _allItems)
          if (_qty(item.id) > 0)
            {
              'name': item.name,
              'price': item.price,
              'quantity': _qty(item.id),
            },
      ];

      await FirebaseFirestore.instance.collection(_ordersCollection).add({
        'userId': user.uid,
        'userName': user.name,
        'studentId': user.studentId,
        'roomNumber': user.roomNumber,
        'dormBuilding': user.dormBuilding,
        'items': orderedItems,
        'originalAmount': total,
        'discountRate': _subscriptionDiscountRate,
        'discountAmount': appliedDiscount,
        'totalAmount': discountedTotal,
        'status': 'placed',
        'prepareImmediately': _prepareImmediately,
        'createdAt': Timestamp.now(),
      });
      if (appliedDiscount > 0) _discountUsedToday = true;

      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.orderPlacedTitle),
          content: Text(s.orderPlacedBody(_formatWon(discountedTotal))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.confirm),
            ),
          ],
        ),
      );
      if (mounted) {
        setState(() {
          _quantities.clear();
          _prepareImmediately = false;
          _selectedTab = 1;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.orderSubmitError)),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SwuSubscriptionStrings(Provider.of<LocaleProvider>(context).isEnglish);
    final uid = Provider.of<AuthProvider>(context, listen: false).currentUser?.uid;

    if (!_categoriesLoaded) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final selectedItems = [
      for (final item in _allItems)
        if (_qty(item.id) > 0) item,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _isSubscribed ? Colors.green.shade50 : Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _isSubscribed ? s.subscribedBadge : s.notSubscribedBadge,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: _isSubscribed ? Colors.green.shade700 : Colors.grey.shade600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: _TabSegment(
                    label: s.tabOrder,
                    selected: _selectedTab == 0,
                    onTap: () => setState(() => _selectedTab = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StreamBuilder<int>(
                    stream: uid == null
                        ? const Stream.empty()
                        : OrderChatUnreadService.watchVendorUnread(uid, _ordersCollection),
                    builder: (context, unreadSnapshot) => _TabSegment(
                      label: s.tabOrderHistory,
                      selected: _selectedTab == 1,
                      badgeCount: unreadSnapshot.data ?? 0,
                      onTap: () => setState(() => _selectedTab = 1),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Icon(Icons.local_offer_outlined, size: 13, color: Colors.grey.shade500),
                const SizedBox(width: 4),
                Text(
                  s.dailyDiscountCapNote(_formatWon(_maxDailyDiscount)),
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _selectedTab,
              children: [
                _buildOrderTab(s),
                _buildHistoryTab(s),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _selectedTab == 0 ? _buildCartBar(s, selectedItems) : null,
    );
  }

  Widget _buildOrderTab(SwuSubscriptionStrings s) {
    if (_categories.isEmpty) {
      return Center(
        child: Text(
          s.categoryMenuComingSoon,
          style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
        ),
      );
    }

    final items = _itemsByCategory[_categories[_selectedCategory].id] ?? [];

    return Column(
      children: [
        SizedBox(
          height: 44,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                for (var c = 0; c < _categories.length; c++) ...[
                  _CategoryChip(
                    label: _categories[c].name,
                    selected: c == _selectedCategory,
                    onTap: () => setState(() => _selectedCategory = c),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 60),
                    child: Center(
                      child: Text(
                        s.categoryMenuComingSoon,
                        style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                      ),
                    ),
                  )
                else
                  for (var row = 0; row < items.length; row += 2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _MenuCard(
                              item: items[row],
                              quantity: _qty(items[row].id),
                              formatWon: _formatWon,
                              onTap: () => _changeQty(items[row].id, 1),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: row + 1 < items.length
                                ? _MenuCard(
                                    item: items[row + 1],
                                    quantity: _qty(items[row + 1].id),
                                    formatWon: _formatWon,
                                    onTap: () => _changeQty(items[row + 1].id, 1),
                                  )
                                : const SizedBox(),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTab(SwuSubscriptionStrings s) {
    final user = Provider.of<AuthProvider>(context).currentUser;
    if (user == null) return const SizedBox();

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection(_ordersCollection)
          .where('userId', isEqualTo: user.uid)
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('주문 내역을 불러오지 못했습니다: ${snapshot.error}'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Text(s.noOrdersYet, style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
          );
        }

        var totalDiscountReceived = 0;
        // 구독 할인은 하루 1회만 적용된다. 같은 날짜에 할인받은 주문이 있는데도
        // 이 주문엔 할인이 없다면, "이미 그날 할인을 썼기 때문"이라는 안내를 보여준다.
        final dayHasDiscount = <String, bool>{};
        for (final doc in docs) {
          final data = doc.data() as Map<String, dynamic>;
          totalDiscountReceived += (data['discountAmount'] as num?)?.toInt() ?? 0;
          final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
          if (createdAt == null) continue;
          final dayKey = '${createdAt.year}-${createdAt.month}-${createdAt.day}';
          if (((data['discountAmount'] as num?)?.toInt() ?? 0) > 0) {
            dayHasDiscount[dayKey] = true;
          }
        }

        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: Column(
                  children: [
                    for (final doc in docs) ...[
                      _OrderHistoryCard(
                        vendorId: widget.vendorId,
                        orderId: doc.id,
                        storeName: widget.title,
                        data: doc.data() as Map<String, dynamic>,
                        formatWon: _formatWon,
                        statusLabel: s.statusLabel,
                        s: s,
                        dayHasDiscount: dayHasDiscount,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
            if (totalDiscountReceived > 0)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.deepOrange.shade50,
                  border: Border(top: BorderSide(color: Colors.grey.shade200)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.savings_outlined, size: 16, color: Colors.deepOrange.shade700),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        s.totalDiscountReceivedLabel(_formatWon(totalDiscountReceived)),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.deepOrange.shade700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCartBar(SwuSubscriptionStrings s, List<_MenuItem> selectedItems) {
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selectedItems.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Column(
                    children: [
                      for (final item in selectedItems) ...[
                        _SelectedItemRow(
                          item: item,
                          quantity: _qty(item.id),
                          formatWon: _formatWon,
                          onDecrease: () => _changeQty(item.id, -1),
                          onIncrease: () => _changeQty(item.id, 1),
                          onRemove: () => _removeItem(item.id),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),
            if (_appliedDiscount > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  children: [
                    Text(
                      s.originalPriceLabel(_formatWon(_total)),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade500,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.deepOrange.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        s.subscriptionDiscountBadge(_formatPercent(_subscriptionDiscountRate * 100)),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepOrange),
                      ),
                    ),
                  ],
                ),
              ),
            if (selectedItems.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 16, 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _prepareImmediately,
                      onChanged: (value) => _onPrepareImmediatelyChanged(value, s),
                    ),
                    GestureDetector(
                      onTap: () => _onPrepareImmediatelyChanged(!_prepareImmediately, s),
                      child: Text(s.prepareImmediatelyLabel, style: const TextStyle(fontSize: 13)),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s.defaultPrepareNote,
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.totalLabel(_formatWon(_discountedTotal)),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _isSubmitting ? null : () => _placeOrder(s),
                    style: ElevatedButton.styleFrom(
                      // 전역 버튼 테마의 기본 minimumSize가 Size(double.infinity, ...)라
                      // Row 안에 다른 위젯과 나란히 두려면 명시적으로 유한한 크기로 덮어써야 한다.
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text(s.orderButton, style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabSegment extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  const _TabSegment({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? Colors.deepOrange : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: selected ? Colors.deepOrange : Colors.grey.shade500,
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  constraints: const BoxConstraints(minWidth: 18),
                  decoration: BoxDecoration(
                    color: Colors.redAccent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeCount > 99 ? '99+' : '$badgeCount',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderHistoryCard extends StatelessWidget {
  final String vendorId;
  final String orderId;
  final String storeName;
  final Map<String, dynamic> data;
  final String Function(int) formatWon;
  final String Function(String) statusLabel;
  final SwuSubscriptionStrings s;
  final Map<String, bool> dayHasDiscount;

  const _OrderHistoryCard({
    required this.vendorId,
    required this.orderId,
    required this.storeName,
    required this.data,
    required this.formatWon,
    required this.statusLabel,
    required this.s,
    required this.dayHasDiscount,
  });

  Color _statusColor(String status) {
    switch (status) {
      case 'placed':
        return Colors.orange;
      case 'preparing':
        return Colors.blue;
      case 'ready':
        return Colors.purple;
      case 'completed':
        return Colors.green;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = (data['items'] as List<dynamic>? ?? []);
    final totalAmount = (data['totalAmount'] as num?)?.toInt() ?? 0;
    final originalAmount = (data['originalAmount'] as num?)?.toInt();
    final discountAmount = (data['discountAmount'] as num?)?.toInt() ?? 0;
    // 주문 당시 실제로 적용된 할인율(매장이 이후 설정을 바꿔도 과거 주문의 표시는 바뀌지 않는다).
    final appliedDiscountRate = (data['discountRate'] as num?)?.toDouble() ?? 0.07;
    final status = data['status'] as String? ?? 'placed';
    final prepareImmediately = data['prepareImmediately'] as bool? ?? false;
    final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
    final statusColor = _statusColor(status);
    final unreadCount = (data['studentUnreadCount'] as num?)?.toInt() ?? 0;

    // 이 주문엔 할인이 없는데, 같은 날 다른 주문엔 할인이 있었다면 "1일 1회" 제한 때문임을 안내한다.
    final dayKey = createdAt == null ? null : '${createdAt.year}-${createdAt.month}-${createdAt.day}';
    final showDailyLimitNote = discountAmount == 0 && dayKey != null && (dayHasDiscount[dayKey] ?? false);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                createdAt != null ? DateFormat('yyyy.MM.dd HH:mm').format(createdAt) : '',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const Spacer(),
              if (prepareImmediately) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.flash_on, size: 12, color: Colors.red.shade600),
                      const SizedBox(width: 2),
                      Text(
                        s.prepareImmediatelyBadge,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red.shade600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  statusLabel(status),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item['name']} x${item['quantity']}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text('${formatWon(((item['price'] as num).toInt()) * ((item['quantity'] as num).toInt()))}원',
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          const Divider(height: 16),
          if (originalAmount != null && originalAmount > totalAmount)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  s.originalPriceLabel(formatWon(originalAmount)),
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade500,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  s.subscriptionDiscountBadge(_formatPercent(appliedDiscountRate * 100)),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepOrange),
                ),
              ],
            ),
          Row(
            children: [
              if (showDailyLimitNote)
                Text(
                  s.dailyDiscountAlreadyUsedNote,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              const Spacer(),
              Text(
                '${formatWon(totalAmount)}원',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => OrderChatScreen(
                    vendorId: vendorId,
                    orderId: orderId,
                    storeName: storeName,
                  ),
                ),
              ),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.deepOrange),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.chat_bubble_outline, size: 16),
                  const SizedBox(width: 6),
                  Text(s.chatWithStoreButton, style: const TextStyle(fontSize: 13)),
                  if (unreadCount > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 18),
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Colors.deepOrange : Colors.grey.shade100,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: selected ? Colors.white : Colors.grey.shade700,
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuCard extends StatelessWidget {
  final _MenuItem item;
  final int quantity;
  final String Function(int) formatWon;
  final VoidCallback onTap;

  const _MenuCard({
    required this.item,
    required this.quantity,
    required this.formatWon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final selected = quantity > 0;
    return Material(
      color: selected ? Colors.deepOrange.shade50 : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? Colors.deepOrange.shade200 : Colors.grey.shade300),
          ),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 6),
                  Text('${formatWon(item.price)}원', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              ),
              if (selected)
                Positioned(
                  top: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.deepOrange,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$quantity',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedItemRow extends StatelessWidget {
  final _MenuItem item;
  final int quantity;
  final String Function(int) formatWon;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;
  final VoidCallback onRemove;

  const _SelectedItemRow({
    required this.item,
    required this.quantity,
    required this.formatWon,
    required this.onDecrease,
    required this.onIncrease,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Material(
          color: Colors.red.shade50,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onRemove,
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Icon(Icons.close, size: 14, color: Colors.red.shade600),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              Text('${formatWon(item.price)}원', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ],
          ),
        ),
        _QtyButton(icon: Icons.remove, onTap: quantity > 0 ? onDecrease : null),
        SizedBox(
          width: 26,
          child: Text('$quantity', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
        _QtyButton(icon: Icons.add, onTap: onIncrease),
      ],
    );
  }
}

class _QtyButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _QtyButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: enabled ? Colors.deepOrange.shade100 : Colors.grey.shade100,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, size: 14, color: enabled ? Colors.deepOrange.shade700 : Colors.grey.shade400),
        ),
      ),
    );
  }
}
