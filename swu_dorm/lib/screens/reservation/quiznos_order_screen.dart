import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../../providers/locale_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/swu_subscription_strings.dart';

class _MenuItem {
  final String category;
  final String name;
  final int price;

  const _MenuItem({required this.category, required this.name, required this.price});
}

/// 퀴즈노스 메뉴 선택/주문 화면.
/// 카테고리는 매장 키오스크 화면 기준으로 구성했고, "Q 스페셜" 품목/가격은 실제 메뉴판 사진을
/// 보고 그대로 옮겼다. 나머지 카테고리는 사진이 없어 아직 비어 있다.
/// "주문하기"는 top-level `quiznos_orders` 컬렉션에 주문을 저장한다
/// (구독앱(swu_dorm_s)에서 업체가 이 컬렉션을 실시간으로 구독해 확인한다).
class QuiznosOrderScreen extends StatefulWidget {
  const QuiznosOrderScreen({super.key});

  @override
  State<QuiznosOrderScreen> createState() => _QuiznosOrderScreenState();
}

class _QuiznosOrderScreenState extends State<QuiznosOrderScreen> {
  static const _categories = [
    'Q 스페셜',
    '델리/치킨/터키',
    '밸류/스테이크/스페셜',
    '피자/샐러드/스프',
    'Q-Cafe(커피/티)',
  ];

  static const _allItems = [
    _MenuItem(category: 'Q 스페셜', name: '햄&치즈', price: 4600),
    _MenuItem(category: 'Q 스페셜', name: '씨푸드샐러드', price: 4600),
    _MenuItem(category: 'Q 스페셜', name: '치폴레햄', price: 4600),
    _MenuItem(category: 'Q 스페셜', name: '더블치즈스테이크', price: 7500),
    _MenuItem(category: 'Q 스페셜', name: '체다스테이크', price: 7700),
    _MenuItem(category: 'Q 스페셜', name: '블랙앵거스터키', price: 8300),
    _MenuItem(category: 'Q 스페셜', name: '치폴레쉬림프', price: 6400),
    _MenuItem(category: 'Q 스페셜', name: '코리안불고기', price: 6400),
  ];

  int _selectedTab = 0;
  int _selectedCategory = 0;
  final Map<int, int> _quantities = {};
  bool _isSubmitting = false;
  int _todayDiscountUsed = 0;

  @override
  void initState() {
    super.initState();
    _loadTodayDiscountUsed();
  }

  Future<void> _loadTodayDiscountUsed() async {
    final user = Provider.of<AuthProvider>(context, listen: false).currentUser;
    if (user == null) return;
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final snapshot = await FirebaseFirestore.instance
        .collection('quiznos_orders')
        .where('userId', isEqualTo: user.uid)
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
        .get();
    var used = 0;
    for (final doc in snapshot.docs) {
      used += ((doc.data()['discountAmount'] as num?)?.toInt() ?? 0);
    }
    if (mounted) setState(() => _todayDiscountUsed = used);
  }

  int _qty(int index) => _quantities[index] ?? 0;

  void _changeQty(int index, int delta) {
    setState(() {
      final next = (_qty(index) + delta).clamp(0, 99);
      _quantities[index] = next;
    });
  }

  void _removeItem(int index) {
    setState(() => _quantities[index] = 0);
  }

  int get _total {
    var sum = 0;
    for (var i = 0; i < _allItems.length; i++) {
      sum += _allItems[i].price * _qty(i);
    }
    return sum;
  }

  // 이 화면은 일반 주문이 아니라 구독 주문이라 정상가에서 7% 할인된 금액으로 결제한다.
  // 단, 할인 혜택 남용을 막기 위해 하루 할인 총액은 최대 2,000원으로 제한한다.
  static const double _subscriptionDiscountRate = 0.07;
  static const int _maxDailyDiscount = 2000;

  int get _rawDiscount => (_total * _subscriptionDiscountRate).round();

  int get _appliedDiscount {
    final remainingCap = (_maxDailyDiscount - _todayDiscountUsed).clamp(0, _maxDailyDiscount);
    return _rawDiscount < remainingCap ? _rawDiscount : remainingCap;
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

    final appliedDiscount = _appliedDiscount;
    final discountedTotal = _discountedTotal;

    setState(() => _isSubmitting = true);
    try {
      final orderedItems = [
        for (var i = 0; i < _allItems.length; i++)
          if (_qty(i) > 0)
            {
              'name': _allItems[i].name,
              'price': _allItems[i].price,
              'quantity': _qty(i),
            },
      ];

      await FirebaseFirestore.instance.collection('quiznos_orders').add({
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
        'createdAt': Timestamp.now(),
      });
      _todayDiscountUsed += appliedDiscount;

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
      if (mounted) setState(() => _quantities.clear());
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
    final selectedIndices = [
      for (var i = 0; i < _allItems.length; i++)
        if (_qty(i) > 0) i,
    ];

    return Scaffold(
      appBar: AppBar(title: Text(s.quiznosTitle)),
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
                  child: _TabSegment(
                    label: s.tabOrderHistory,
                    selected: _selectedTab == 1,
                    onTap: () => setState(() => _selectedTab = 1),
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
                  s.dailyDiscountCapNote,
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
      bottomNavigationBar: _selectedTab == 0 ? _buildCartBar(s, selectedIndices) : null,
    );
  }

  Widget _buildOrderTab(SwuSubscriptionStrings s) {
    final categoryName = _categories[_selectedCategory];
    final itemIndices = [
      for (var i = 0; i < _allItems.length; i++)
        if (_allItems[i].category == categoryName) i,
    ];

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
                    label: _categories[c],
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
                if (itemIndices.isEmpty)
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
                  for (var row = 0; row < itemIndices.length; row += 2)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _MenuCard(
                              item: _allItems[itemIndices[row]],
                              quantity: _qty(itemIndices[row]),
                              formatWon: _formatWon,
                              onTap: () => _changeQty(itemIndices[row], 1),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: row + 1 < itemIndices.length
                                ? _MenuCard(
                                    item: _allItems[itemIndices[row + 1]],
                                    quantity: _qty(itemIndices[row + 1]),
                                    formatWon: _formatWon,
                                    onTap: () => _changeQty(itemIndices[row + 1], 1),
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
          .collection('quiznos_orders')
          .where('userId', isEqualTo: user.uid)
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Text(s.noOrdersYet, style: TextStyle(fontSize: 14, color: Colors.grey.shade600)),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            children: [
              for (final doc in docs) ...[
                _OrderHistoryCard(
                  data: doc.data() as Map<String, dynamic>,
                  formatWon: _formatWon,
                  statusLabel: s.statusLabel,
                  s: s,
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildCartBar(SwuSubscriptionStrings s, List<int> selectedIndices) {
    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selectedIndices.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Column(
                    children: [
                      for (final i in selectedIndices) ...[
                        _SelectedItemRow(
                          item: _allItems[i],
                          quantity: _qty(i),
                          formatWon: _formatWon,
                          onDecrease: () => _changeQty(i, -1),
                          onIncrease: () => _changeQty(i, 1),
                          onRemove: () => _removeItem(i),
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
                        s.subscriptionDiscountBadge,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepOrange),
                      ),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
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

  const _TabSegment({required this.label, required this.selected, required this.onTap});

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
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: selected ? Colors.deepOrange : Colors.grey.shade500,
            ),
          ),
        ),
      ),
    );
  }
}

class _OrderHistoryCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final String Function(int) formatWon;
  final String Function(String) statusLabel;
  final SwuSubscriptionStrings s;

  const _OrderHistoryCard({
    required this.data,
    required this.formatWon,
    required this.statusLabel,
    required this.s,
  });

  Color _statusColor(String status) {
    switch (status) {
      case 'placed':
        return Colors.orange;
      case 'preparing':
        return Colors.blue;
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
    final status = data['status'] as String? ?? 'placed';
    final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
    final statusColor = _statusColor(status);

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
                  s.subscriptionDiscountBadge,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepOrange),
                ),
              ],
            ),
          Row(
            children: [
              const Spacer(),
              Text(
                '${formatWon(totalAmount)}원',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ],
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
