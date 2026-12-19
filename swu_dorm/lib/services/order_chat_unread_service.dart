import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';

/// SWU구독(퀴즈노스/추밥/팬도로시) 주문 채팅 중 매장이 보냈지만 아직 보지
/// 않은 메시지 수를 모든 매장에 걸쳐 합산해 스트림으로 내보낸다.
/// 각 주문 문서의 studentUnreadCount 필드(채팅 화면 진입 시 0으로 초기화됨)를
/// 합산한 값이며, 편의기능 목록의 SWU구독 항목 숫자 배지에 쓰인다.
class OrderChatUnreadService {
  static const _vendorOrdersCollections = ['quiznos_orders', 'chubap_orders', 'pedorosi_orders'];

  /// 매장 한 곳(vendorOrdersCollection, 예: 'quiznos_orders')에서 이 학생의 주문 중
  /// 아직 읽지 않은 매장 메시지 수. SWU구독 매장 목록의 매장별 카드 배지에 쓰인다.
  static Stream<int> watchVendorUnread(String uid, String vendorOrdersCollection) {
    return FirebaseFirestore.instance
        .collection(vendorOrdersCollection)
        .where('userId', isEqualTo: uid)
        .snapshots()
        .map((snapshot) => snapshot.docs.fold<int>(
              0,
              (total, doc) => total + ((doc.data()['studentUnreadCount'] as num?)?.toInt() ?? 0),
            ));
  }

  static Stream<int> watchTotalUnread(String uid) {
    late final StreamController<int> controller;
    final counts = List<int>.filled(_vendorOrdersCollections.length, 0);
    final received = List<bool>.filled(_vendorOrdersCollections.length, false);
    final subs = <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];

    void emitIfReady() {
      if (received.any((r) => !r)) return;
      controller.add(counts.fold<int>(0, (total, c) => total + c));
    }

    controller = StreamController<int>.broadcast(
      onListen: () {
        for (var i = 0; i < _vendorOrdersCollections.length; i++) {
          final index = i;
          subs.add(
            FirebaseFirestore.instance
                .collection(_vendorOrdersCollections[index])
                .where('userId', isEqualTo: uid)
                .snapshots()
                .listen((snapshot) {
              counts[index] = snapshot.docs.fold<int>(
                0,
                (total, doc) => total + ((doc.data()['studentUnreadCount'] as num?)?.toInt() ?? 0),
              );
              received[index] = true;
              emitIfReady();
            }),
          );
        }
      },
      onCancel: () async {
        for (final sub in subs) {
          await sub.cancel();
        }
        subs.clear();
      },
    );
    return controller.stream;
  }
}
