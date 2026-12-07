import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/locale_provider.dart';
import '../../utils/swu_subscription_strings.dart';
import 'quiznos_order_screen.dart';

/// SWU구독 화면. 기숙사 인근 제휴 매장 구독 서비스를 카드로 보여준다.
/// 각 매장의 상세 기능이 정해지는 대로 카드의 onTap을 채워 넣으면 된다.
class SwuSubscriptionScreen extends StatelessWidget {
  const SwuSubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = SwuSubscriptionStrings(Provider.of<LocaleProvider>(context).isEnglish);
    return Scaffold(
      appBar: AppBar(title: Text(s.title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _VendorCard(
              imageAsset: 'assets/images/Quiznos.jpg',
              title: s.quiznosTitle,
              subtitle: s.quiznosSubtitle,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const QuiznosOrderScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VendorCard extends StatelessWidget {
  final String imageAsset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _VendorCard({
    required this.imageAsset,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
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
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                child: Image.asset(
                  imageAsset,
                  width: 88,
                  height: 88,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 4),
                    Text(subtitle, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Icon(Icons.chevron_right, color: Colors.grey.shade400),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
