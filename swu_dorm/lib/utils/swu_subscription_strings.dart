// SWU구독 화면에서 사용하는 다국어 문자열
class SwuSubscriptionStrings {
  final bool isEnglish;
  const SwuSubscriptionStrings(this.isEnglish);

  String _t(String ko, String en) => isEnglish ? en : ko;

  String get title => _t('SWU구독', 'SWU Subscription');
  String get hubSubtitle =>
      _t('준비 중인 기능입니다', 'This feature is coming soon');

  String get quiznosTitle => _t('퀴즈노스', 'Quiznos');
  String get quiznosSubtitle =>
      _t('기숙사 인근 샌드위치 전문점', 'Sandwich shop near the dormitory');

  // 주문/주문내역 탭
  String get tabOrder => _t('주문', 'Order');
  String get tabOrderHistory => _t('주문내역', 'Order History');
  String get noOrdersYet => _t('아직 주문 내역이 없습니다', 'No orders yet');

  String statusLabel(String status) {
    switch (status) {
      case 'placed':
        return _t('주문접수', 'Received');
      case 'preparing':
        return _t('준비중', 'Preparing');
      case 'completed':
        return _t('완료', 'Completed');
      case 'cancelled':
        return _t('취소됨', 'Cancelled');
      default:
        return status;
    }
  }

  // 메뉴/주문 화면
  String get categoryMenuComingSoon =>
      _t('이 카테고리의 메뉴는 준비 중입니다', 'This category is coming soon');
  String totalLabel(String amount) => _t('총 금액 $amount원', 'Total ₩$amount');
  String originalPriceLabel(String amount) => _t('정상가 $amount원', 'Regular ₩$amount');
  String get subscriptionDiscountBadge => _t('구독 7% 할인', 'Subscription -7%');
  String get dailyDiscountCapNote =>
      _t('구독 할인은 하루 최대 2,000원까지 적용됩니다', 'Subscription discount is capped at ₩2,000 per day');
  String get orderButton => _t('주문하기', 'Place Order');
  String get selectAtLeastOneItem =>
      _t('메뉴를 1개 이상 선택해주세요', 'Please select at least one item');
  String get orderPlacedTitle => _t('주문이 접수되었습니다', 'Order placed');
  String orderPlacedBody(String amount) => _t(
      '총 $amount원 주문이 매장에 전달되었습니다.',
      'Your order totaling ₩$amount has been sent to the store.');
  String get orderSubmitError =>
      _t('주문 중 오류가 발생했습니다. 다시 시도해주세요.', 'An error occurred while placing the order. Please try again.');
  String get confirm => _t('확인', 'OK');
}
