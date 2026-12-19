import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locale_provider.dart';
import '../../services/order_chat_unread_service.dart';
import '../../utils/swu_subscription_strings.dart';
import 'vendor_order_screen.dart';

/// "HH:mm" 문자열을 자정으로부터의 분(minute)으로 변환한다. 파싱 실패 시 0.
int _minutesSinceMidnight(String hhmm) {
  final parts = hhmm.split(':');
  final hour = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? 0;
  final minute = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
  return hour * 60 + minute;
}

/// 현재 시각이 [openTime, closeTime) 영업시간 안에 있는지. 마감이 오픈보다 이른 경우
/// (예: 18:00~02:00처럼 자정을 넘기는 영업시간)도 지원한다.
bool _isWithinBusinessHours(DateTime now, String openTime, String closeTime) {
  final nowMinutes = now.hour * 60 + now.minute;
  final openMinutes = _minutesSinceMidnight(openTime);
  final closeMinutes = _minutesSinceMidnight(closeTime);
  if (openMinutes <= closeMinutes) {
    return nowMinutes >= openMinutes && nowMinutes < closeMinutes;
  }
  return nowMinutes >= openMinutes || nowMinutes < closeMinutes;
}

/// SWU구독 화면. 기숙사 인근 제휴 매장(퀴즈노스/추밥/팬도로시) 구독 서비스를 카드로 보여준다.
/// 구독 여부는 `subscriptions/{uid}` 문서의 매장별 필드(boolean)로 읽는다.
/// "구독하기"를 누르면 `{vendorId}_subscription_requests`에 대기(pending) 신청을 등록해
/// 구독앱(swu_dorm_s)의 구독자관리 화면에 뜨게 하고, 실제 매장 결제/확인은 방문해서
/// 처리하도록 안내한다. 승인되면 구독앱에서 subscriptions/{uid}.{vendorId}를 true로 바꾼다.
///
/// 구독 기간(구독앱 매장관리에서 매장이 설정하는 구독일수, expiresAt)이 있어, 이 화면이 열릴 때마다
/// `{vendorId}_subscription_requests`의 expiresAt을 읽어 남은 일수(D-day)를 보여주고,
/// 기한이 지났으면 학생 본인 권한으로 status를 expired로, subscriptions.{vendorId}를
/// false로 바꿔 자동 미구독 처리한다(구독앱의 만료 체크와는 별개의 보조 경로).
class SwuSubscriptionScreen extends StatelessWidget {
  const SwuSubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = SwuSubscriptionStrings(Provider.of<LocaleProvider>(context).isEnglish);
    final user = Provider.of<AuthProvider>(context).currentUser;

    return Scaffold(
      appBar: AppBar(title: Text(s.title)),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: user == null
            ? null
            : FirebaseFirestore.instance.collection('subscriptions').doc(user.uid).snapshots(),
        builder: (context, subscriptionSnapshot) {
          if (subscriptionSnapshot.connectionState == ConnectionState.waiting &&
              !subscriptionSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = subscriptionSnapshot.data?.data() ?? const <String, dynamic>{};
          bool isSubscribed(String vendorId) => data[vendorId] == true;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _VendorSubscriptionGate(
                  vendorId: 'quiznos',
                  user: user,
                  s: s,
                  isSubscribed: isSubscribed('quiznos'),
                  imageAsset: 'assets/images/Quiznos.jpg',
                  title: s.quiznosTitle,
                  subtitle: s.quiznosSubtitle,
                ),
                const SizedBox(height: 12),
                _VendorSubscriptionGate(
                  vendorId: 'chubap',
                  user: user,
                  s: s,
                  isSubscribed: isSubscribed('chubap'),
                  icon: Icons.rice_bowl_outlined,
                  title: s.chubapTitle,
                  subtitle: s.chubapSubtitle,
                ),
                const SizedBox(height: 12),
                _VendorSubscriptionGate(
                  vendorId: 'pedorosi',
                  user: user,
                  s: s,
                  isSubscribed: isSubscribed('pedorosi'),
                  icon: Icons.storefront_outlined,
                  title: s.pedorosiTitle,
                  subtitle: s.pedorosiSubtitle,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 매장 하나의 구독 만료(D-day)/자동 미구독 체크와 카드를 함께 묶은 위젯.
/// `{vendorId}_subscription_requests/{uid}`를 읽어 승인된 구독의 남은 일수를 계산하고,
/// 기한이 지나면 본인 권한으로 자동 만료 처리한다.
class _VendorSubscriptionGate extends StatefulWidget {
  final String vendorId;
  final UserModel? user;
  final SwuSubscriptionStrings s;
  final bool isSubscribed;
  final String? imageAsset;
  final IconData? icon;
  final String title;
  final String subtitle;

  const _VendorSubscriptionGate({
    required this.vendorId,
    required this.user,
    required this.s,
    required this.isSubscribed,
    this.imageAsset,
    this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  State<_VendorSubscriptionGate> createState() => _VendorSubscriptionGateState();
}

class _VendorSubscriptionGateState extends State<_VendorSubscriptionGate> {
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    // 영업시간 기준 자동 전환(OPEN/CLOSE)이 시각 경계를 지날 때도 다시 그려지도록 주기적으로 갱신한다.
    _tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _autoExpire(String uid) async {
    final batch = FirebaseFirestore.instance.batch();
    batch.update(FirebaseFirestore.instance.collection('${widget.vendorId}_subscription_requests').doc(uid), {
      'status': 'expired',
    });
    batch.set(
      FirebaseFirestore.instance.collection('subscriptions').doc(uid),
      {widget.vendorId: false},
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  @override
  Widget build(BuildContext context) {
    final vendorId = widget.vendorId;
    final user = widget.user;
    final s = widget.s;
    final isSubscribed = widget.isSubscribed;
    final imageAsset = widget.imageAsset;
    final icon = widget.icon;
    final title = widget.title;
    final subtitle = widget.subtitle;

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('vendor_store_status').doc(vendorId).snapshots(),
      builder: (context, storeSnapshot) {
        if (storeSnapshot.connectionState == ConnectionState.waiting && !storeSnapshot.hasData) {
          return const _VendorCardSkeleton();
        }
        final storeData = storeSnapshot.data?.data();
        final autoOpenEnabled = storeData?['isOpen'] as bool? ?? false;
        final openTime = storeData?['openTime'] as String? ?? '09:00';
        final closeTime = storeData?['closeTime'] as String? ?? '21:00';
        final isStoreOpen = autoOpenEnabled && _isWithinBusinessHours(DateTime.now(), openTime, closeTime);
        final monthlyFee = (storeData?['monthlyFee'] as num?)?.toInt() ?? 0;
        final discountRate = (storeData?['discountRate'] as num?)?.toDouble() ?? 0.07;
        final maxDailyDiscount = (storeData?['maxDailyDiscount'] as num?)?.toInt() ?? 2000;
        final subscriptionDays = (storeData?['subscriptionDays'] as num?)?.toInt() ?? 31;
        // 구독앱 매장관리에서 매장 사진을 올리면(imageUrl) 번들 에셋/아이콘 대신 그 사진을 보여준다.
        final imageUrl = storeData?['imageUrl'] as String?;

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: user == null
              ? null
              : FirebaseFirestore.instance.collection('${vendorId}_subscription_requests').doc(user.uid).snapshots(),
          builder: (context, requestSnapshot) {
            if (user != null &&
                requestSnapshot.connectionState == ConnectionState.waiting &&
                !requestSnapshot.hasData) {
              return const _VendorCardSkeleton();
            }
            final requestData = requestSnapshot.data?.data();
            final requestStatus = requestData?['status'] as String?;
            final expiresAt = (requestData?['expiresAt'] as Timestamp?)?.toDate();

            int? daysLeft;
            if (requestStatus == 'approved' && expiresAt != null) {
              if (!expiresAt.isAfter(DateTime.now())) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _autoExpire(user!.uid));
              } else {
                // 시각(시:분:초)까지 그대로 빼면, 승인 시각보다 조회 시각이 조금만 늦어도
                // 하루가 통째로 깎여 보인다(예: 32일로 설정해도 D-31로 표시).
                // 날짜만 비교해 당일 내내 설정한 일수가 그대로 보이게 한다.
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
                final expiryDate = DateTime(expiresAt.year, expiresAt.month, expiresAt.day);
                daysLeft = expiryDate.difference(today).inDays;
                if (daysLeft < 0) daysLeft = 0;
              }
            }

            return StreamBuilder<int>(
              stream: user == null
                  ? const Stream.empty()
                  : OrderChatUnreadService.watchVendorUnread(user.uid, '${vendorId}_orders'),
              builder: (context, unreadSnapshot) {
                return _VendorCard(
              imageUrl: imageUrl,
              imageAsset: imageAsset,
              icon: icon,
              title: title,
              subtitle: subtitle,
              isSubscribed: isSubscribed,
              isPending: requestStatus == 'pending',
              daysLeft: daysLeft,
              isStoreOpen: isStoreOpen,
              openTime: openTime,
              closeTime: closeTime,
              monthlyFee: monthlyFee,
              unreadCount: unreadSnapshot.data ?? 0,
              s: s,
              onTap: () {
                if (!isStoreOpen) {
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      content: Text(s.storeClosedMessage(openTime, closeTime)),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.confirm)),
                      ],
                    ),
                  );
                  return;
                }
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => VendorOrderScreen(vendorId: vendorId, title: title)),
                );
              },
              onSubscribeTap: () => _requestSubscription(
                context,
                s,
                user,
                vendorId,
                monthlyFee: monthlyFee,
                discountRate: discountRate,
                maxDailyDiscount: maxDailyDiscount,
                subscriptionDays: subscriptionDays,
              ),
                );
              },
            );
          },
        );
      },
    );
  }
}

Future<void> _requestSubscription(
  BuildContext context,
  SwuSubscriptionStrings s,
  UserModel? user,
  String vendorId, {
  required int monthlyFee,
  required double discountRate,
  required int maxDailyDiscount,
  required int subscriptionDays,
}) async {
  if (user == null) return;

  final contact = await showDialog<(String, String)>(
    context: context,
    builder: (ctx) => _SubscribeApplyDialog(
      s: s,
      initialName: user.name,
      initialPhone: user.phoneNumber,
      monthlyFee: monthlyFee,
      discountRate: discountRate,
      maxDailyDiscount: maxDailyDiscount,
      subscriptionDays: subscriptionDays,
    ),
  );
  if (contact == null) return;
  final (contactName, contactPhone) = contact;

  await FirebaseFirestore.instance.collection('${vendorId}_subscription_requests').doc(user.uid).set({
    'userId': user.uid,
    'userName': user.name,
    'studentId': user.studentId,
    'roomNumber': user.roomNumber,
    'dormBuilding': user.dormBuilding,
    'contactName': contactName,
    'contactPhone': contactPhone,
    'status': 'pending',
    'requestedAt': Timestamp.now(),
  });
}

String _formatWon(int amount) {
  final digits = amount.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

// 7.000000000000001 같은 부동소수점 오차 없이 소수점 1자리까지만 보여준다.
// value는 이미 퍼센트 단위(예: 4.5)로 받는다.
String _formatPercent(double value) {
  final rounded = (value * 10).round() / 10;
  return rounded == rounded.roundToDouble() ? rounded.toInt().toString() : rounded.toStringAsFixed(1);
}

class _SubscribeApplyDialog extends StatefulWidget {
  final SwuSubscriptionStrings s;
  final String initialName;
  final String initialPhone;
  final int monthlyFee;
  final double discountRate;
  final int maxDailyDiscount;
  final int subscriptionDays;

  const _SubscribeApplyDialog({
    required this.s,
    required this.initialName,
    required this.initialPhone,
    required this.monthlyFee,
    required this.discountRate,
    required this.maxDailyDiscount,
    required this.subscriptionDays,
  });

  @override
  State<_SubscribeApplyDialog> createState() => _SubscribeApplyDialogState();
}

class _SubscribeApplyDialogState extends State<_SubscribeApplyDialog> {
  late final _nameController = TextEditingController(text: widget.initialName);
  late final _phoneController = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.initialPhone.isEmpty ? '010' : widget.initialPhone,
      selection: TextSelection.collapsed(
        offset: widget.initialPhone.isEmpty ? '010'.length : widget.initialPhone.length,
      ),
    ),
  );

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.s.subscribeFillAllFields)),
      );
      return;
    }
    Navigator.pop(context, (name, phone));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return AlertDialog(
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.deepOrange.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.monthlyFee > 0)
                    _InfoRow(label: s.monthlyFeeInfoLabel, value: '${_formatWon(widget.monthlyFee)}원'),
                  _InfoRow(
                    label: s.discountRateInfoLabel,
                    value: '${_formatPercent(widget.discountRate * 100)}%',
                  ),
                  _InfoRow(
                    label: s.discountLimitInfoLabel,
                    value: s.discountLimitInfoValue(_formatWon(widget.maxDailyDiscount)),
                  ),
                  _InfoRow(
                    label: s.subscriptionDaysInfoLabel,
                    value: s.subscriptionDaysInfoValue(widget.subscriptionDays),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(s.subscribeInfoMessage),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(labelText: s.subscribeNameLabel),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: s.subscribePhoneLabel),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(onPressed: _submit, child: Text(s.subscribeApplyButton)),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700)),
          ),
          Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

class _VendorCard extends StatelessWidget {
  final String? imageUrl;
  final String? imageAsset;
  final IconData? icon;
  final String title;
  final String subtitle;
  final bool isSubscribed;
  final bool isPending;
  final int? daysLeft;
  final bool isStoreOpen;
  final String openTime;
  final String closeTime;
  final int monthlyFee;
  final int unreadCount;
  final SwuSubscriptionStrings s;
  final VoidCallback onTap;
  final VoidCallback onSubscribeTap;

  const _VendorCard({
    this.imageUrl,
    this.imageAsset,
    this.icon,
    required this.title,
    required this.subtitle,
    required this.isSubscribed,
    required this.isPending,
    this.daysLeft,
    required this.isStoreOpen,
    required this.openTime,
    required this.closeTime,
    required this.monthlyFee,
    this.unreadCount = 0,
    required this.s,
    required this.onTap,
    required this.onSubscribeTap,
  }) : assert(imageAsset != null || icon != null);

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: isStoreOpen ? 1 : 0.55,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (imageUrl != null && imageUrl!.isNotEmpty)
                  ClipRRect(
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                    child: Image.network(
                      imageUrl!,
                      width: 88,
                      height: 88,
                      fit: BoxFit.cover,
                      errorBuilder: (context, _, __) => Container(
                        width: 88,
                        height: 88,
                        color: Colors.grey.shade100,
                        child: Icon(icon ?? Icons.storefront_outlined, size: 32, color: Colors.grey.shade400),
                      ),
                    ),
                  )
                else if (imageAsset != null)
                  ClipRRect(
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                    child: Image.asset(
                      imageAsset!,
                      width: 88,
                      height: 88,
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  Container(
                    width: 88,
                    height: 88,
                    color: Colors.grey.shade100,
                    child: Icon(icon, size: 32, color: Colors.grey.shade400),
                  ),
                const SizedBox(width: 14),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _Badge(
                              text: isStoreOpen ? s.storeOpenBadge : s.storeClosedBadge,
                              color: isStoreOpen ? Colors.green : Colors.red,
                            ),
                            _Badge(
                              text: isSubscribed ? s.subscribedBadge : s.notSubscribedBadge,
                              color: isSubscribed ? Colors.green : Colors.grey,
                            ),
                            if (isSubscribed && daysLeft != null)
                              _Badge(text: 'D-$daysLeft', color: Colors.deepOrange),
                            if (unreadCount > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.redAccent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.chat_bubble, size: 10, color: Colors.white),
                                    const SizedBox(width: 2),
                                    Text(
                                      unreadCount > 99 ? '99+' : '$unreadCount',
                                      style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(subtitle, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
                        const SizedBox(height: 2),
                        Text(
                          s.storeHoursLabel(openTime, closeTime),
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
                        ),
                        if (monthlyFee > 0) ...[
                          const SizedBox(height: 2),
                          Text(
                            s.monthlyFeeLabel(_formatWon(monthlyFee)),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                        if (!isSubscribed) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: isPending
                                ? Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade200,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      s.pendingSubscriptionLabel,
                                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                    ),
                                  )
                                : OutlinedButton(
                                    onPressed: onSubscribeTap,
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: Size.zero,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      foregroundColor: Colors.deepOrange,
                                      side: const BorderSide(color: Colors.deepOrange),
                                    ),
                                    child: Text(s.subscribeButton, style: const TextStyle(fontSize: 12)),
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 14, top: 32),
                  child: Icon(Icons.chevron_right, color: Colors.grey.shade400),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 매장 데이터(StreamBuilder)가 아직 도착하지 않은 짧은 순간에 보여줄 자리표시자.
/// 실제 카드와 높이를 맞춰 데이터가 도착했을 때 레이아웃이 튀지 않게 한다.
class _VendorCardSkeleton extends StatelessWidget {
  const _VendorCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 116,
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      alignment: Alignment.center,
      child: SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.grey.shade400),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final MaterialColor color;

  const _Badge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, color: color.shade700, fontWeight: FontWeight.w600),
      ),
    );
  }
}
