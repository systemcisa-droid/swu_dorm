// SWU구독 화면에서 사용하는 다국어 문자열
class SwuSubscriptionStrings {
  final bool isEnglish;
  const SwuSubscriptionStrings(this.isEnglish);

  String _t(String ko, String en) => isEnglish ? en : ko;

  String get title => _t('SWU구독', 'SWU Subscription');
  String get hubSubtitle =>
      _t('교내 가게를 편하게 만나보세요', 'Meet on-campus stores with ease');

  String get quiznosTitle => _t('퀴즈노스', 'Quiznos');
  String get quiznosSubtitle =>
      _t('기숙사 인근 샌드위치 전문점', 'Sandwich shop near the dormitory');

  String get chubapTitle => _t('추밥', 'Chubap');
  String get chubapSubtitle => _t('기숙사 인근 제휴 매장', 'Partner store near the dormitory');
  String get pedorosiTitle => _t('팬도로시', 'Pandorosi');
  String get pedorosiSubtitle => _t('기숙사 인근 제휴 매장', 'Partner store near the dormitory');

  String get subscribedBadge => _t('구독중', 'Subscribed');
  String get notSubscribedBadge => _t('미구독', 'Not subscribed');
  String get subscribeButton => _t('구독하기', 'Subscribe');
  String get pendingSubscriptionLabel => _t('구독대기중', 'Pending approval');
  String get subscribeInfoMessage =>
      _t('매장에 방문해서 구독 신청하시면 됩니다.', 'Please visit the store in person to apply for a subscription.');
  String get subscribeNameLabel => _t('이름', 'Name');
  String get subscribePhoneLabel => _t('전화번호', 'Phone number');
  String get subscribeApplyButton => _t('신청', 'Apply');
  String get subscribeFillAllFields =>
      _t('이름과 전화번호를 모두 입력해주세요', 'Please enter both your name and phone number');

  // 주문/주문내역 탭
  String get tabOrder => _t('주문', 'Order');
  String get tabOrderHistory => _t('주문내역', 'Order History');
  String get noOrdersYet => _t('아직 주문 내역이 없습니다', 'No orders yet');

  String statusLabel(String status) {
    switch (status) {
      case 'placed':
        return _t('주문접수', 'Received');
      case 'preparing':
        return _t('준비시작', 'Preparing');
      case 'ready':
        return _t('메뉴준비완료', 'Ready');
      case 'completed':
        return _t('결재완료', 'Payment completed');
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
  String subscriptionDiscountBadge(String percent) =>
      _t('구독 $percent% 할인', 'Subscription -$percent%');
  String get dailyDiscountAlreadyUsedNote =>
      _t('구독할인은 1일 1회입니다', 'Subscription discount is limited to once per day');
  String totalDiscountReceivedLabel(String amount) =>
      _t('지금까지 받은 구독 할인 총액 $amount원', 'Total subscription discount received so far ₩$amount');
  String dailyDiscountCapNote(String amount) => _t(
      '구독 할인은 하루 1회, 최대 $amount원까지 적용됩니다',
      'Subscription discount applies once per day, up to ₩$amount');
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

  String get storeOpenBadge => _t('영업중', 'Open');
  String get storeClosedBadge => _t('영업종료', 'Closed');
  String storeHoursLabel(String openTime, String closeTime) =>
      _t('영업시간 $openTime~$closeTime', 'Hours $openTime–$closeTime');
  String storeClosedMessage(String openTime, String closeTime) => _t(
      '현재 매장이 영업 종료 상태입니다.\n영업시간: $openTime~$closeTime',
      'The store is currently closed.\nHours: $openTime–$closeTime');
  String monthlyFeeLabel(String amount) => _t('월 구독비용 $amount원', 'Monthly fee ₩$amount');

  // 구독하기 버튼을 눌렀을 때 안내 팝업에 보여주는 구독 조건 정보.
  String get monthlyFeeInfoLabel => _t('월 구독비용', 'Monthly fee');
  String get discountRateInfoLabel => _t('구독 할인율', 'Discount rate');
  String get discountLimitInfoLabel => _t('할인 적용', 'Discount limit');
  String discountLimitInfoValue(String amount) =>
      _t('하루 1회, 최대 $amount원', 'Once per day, up to ₩$amount');
  String get subscriptionDaysInfoLabel => _t('구독일수', 'Duration');
  String subscriptionDaysInfoValue(int days) => _t('$days일', '$days days');

  String get prepareImmediatelyLabel => _t('주문 즉시 준비하기', 'Prepare immediately');
  String get prepareImmediatelyBadge => _t('즉시준비', 'Immediate');
  String get chatWithStoreButton => _t('매장과 채팅하기', 'Chat with store');
  String get noShowWarningMessage => _t(
      '노쇼는 지양해주세요. 찾아가지 않은 메뉴는 폐기됩니다',
      'Please avoid no-shows. Unclaimed orders will be discarded.');
  String get defaultPrepareNote => _t(
      '기본적으로 매장 결제 후 메뉴 준비를 시작합니다.',
      'By default, the store starts preparing after you pay in person.');

  // 구독 채팅 (답장, 반응, 수정/삭제 — 사진/영상 첨부는 지원하지 않는다)
  String get chatMessageHint => _t('메시지를 입력하세요...', 'Write a message...');
  String get chatNoMessagesYet => _t('아직 메시지가 없습니다. 첫 메시지를 보내보세요!', 'No messages yet. Send the first one!');
  String chatSendError(Object e) => _t('전송 오류: $e', 'Send error: $e');
  String get chatMessageCopied => _t('메시지가 복사되었습니다', 'Message copied');

  String get chatMenuCopy => _t('복사', 'Copy');
  String get chatMenuSelectCopy => _t('선택 복사', 'Select text');
  String get chatMenuEdit => _t('수정', 'Edit');
  String get chatMenuDelete => _t('삭제', 'Delete');
  String get chatDeleteMessageTitle => _t('메시지 삭제', 'Delete message');
  String get chatDeleteMessageConfirm => _t('이 메시지를 삭제하시겠습니까?', 'Delete this message?');
  String chatDeleteError(Object e) => _t('삭제 오류: $e', 'Delete error: $e');
  String get chatCancel => _t('취소', 'Cancel');
  String get chatSave => _t('저장', 'Save');
  String get chatClose => _t('닫기', 'Close');
  String get chatEditMessageTitle => _t('메시지 수정', 'Edit message');
  String chatEditError(Object e) => _t('수정 오류: $e', 'Edit error: $e');
  String get chatEditedLabel => _t('(수정됨)', '(edited)');

  String get chatDateFormat => _t('yyyy년 MM월 dd일 (E)', 'MMM d, yyyy (E)');
  String get chatDateLocale => _t('ko', 'en');

  String chatReplyingTo(String name) => _t('$name님에게 답장', 'Replying to $name');
}
