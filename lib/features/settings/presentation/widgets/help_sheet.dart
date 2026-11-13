import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ohara/core/design_system/design_system.dart';
import 'package:ohara/core/localization/l10n_extension.dart';
import 'package:ohara/core/router/route_paths.dart';

/// The answers to the questions she actually arrives with.
///
/// Extracted from the profile menu so Settings can open the same thing: its
/// «مركز المساعدة» row was an empty `onTap: () {}`, and two separate help
/// surfaces would only have drifted apart.
///
/// Deliberately answers rather than links out: there is no help site to link
/// to, and a row that opens a browser to nothing is the same dead end in a
/// different costume.
///
/// When the answers run out, [offerSupport] ends the sheet with the way to a
/// person — «الدعم الفني». Off only where the sheet was opened *from* that
/// screen, which would send her round in a circle.
Future<void> showHelpSheet(BuildContext context, {bool offerSupport = true}) {
  final l10n = context.l10n;
  final router = GoRouter.of(context);
  return DsBottomSheet.showTitled(
    context,
    title: l10n.helpAndFaq,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FaqEntry(question: l10n.faqTracking, answer: l10n.faqTrackingAnswer),
        FaqEntry(question: l10n.faqReturns, answer: l10n.faqReturnsAnswer),
        FaqEntry(question: l10n.faqPayment, answer: l10n.faqPaymentAnswer),
        FaqEntry(
          question: l10n.faqContactSeller,
          answer: l10n.faqContactSellerAnswer,
        ),
        FaqEntry(question: l10n.faqPoints, answer: l10n.rewardsPointsBlurb),
        if (offerSupport) ...[
          const Divider(height: DsSpacing.xl),
          Text(
            l10n.helpStillNeedHelp,
            style: context.dsText.tileTitle.bold,
          ),
          DsGaps.vSm,
          Builder(
            builder: (sheetContext) => PrimaryButton(
              label: l10n.supportContactAction,
              icon: Icons.support_agent_rounded,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                router.push(RoutePaths.support);
              },
            ),
          ),
        ],
      ],
    ),
  );
}

/// One question and its answer.
class FaqEntry extends StatelessWidget {
  const FaqEntry({super.key, required this.question, required this.answer});

  final String question;
  final String answer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: DsSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            question,
            style: context.dsText.tileTitle
                .copyWith(fontWeight: DsTypography.bold),
          ),
          const SizedBox(height: DsSpacing.xxs),
          Text(
            answer,
            style: context.dsText.body
                .copyWith(color: context.dsColors.onSurfaceVariant, height: 1.5),
          ),
        ],
      ),
    );
  }
}
