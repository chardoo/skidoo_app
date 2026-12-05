import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/common/widgets/app_button.dart';
import 'package:jperg_app/core/theme/app_radius.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/purchase/app_store_total.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';

/// What the album's keep/discard pass adds up to, and the button that acts on
/// it: "Get 6 photos – GHS 120.00" over "12 free photos saved automatically".
///
/// The caption is not decoration. Everything arrives selected, so the default
/// action of this screen is to buy every priced photo in the album — the count
/// and the total are the only warning of that, which is why they are in the
/// button itself rather than on a confirmation the person can skip past.
///
/// Free photos ride along with the same press. They cost nothing, so they are
/// stated rather than offered: there is no version of this where someone wants
/// the photos of themselves they don't have to pay for.
///
/// On an iPhone the total is not the sum of the prices
/// ───────────────────────────────────────────────────
/// Apple sells pre-registered price points, so a basket is charged at the rung
/// above it with the App Store's commission grossed up — see
/// `photo_payment_rail.dart`. A button adding up the badges would say "GHS
/// 35.00" and then Apple's sheet would say "$3.49", which is the same money
/// expressed twice with nothing on screen connecting them, at the exact moment
/// somebody is deciding whether to trust the charge.
///
/// So on that rail the button asks the server what the basket really costs and
/// shows both figures. The quote is debounced, because a selection changes
/// once per tap and a price does not need to.
class PhotoPurchaseBar extends StatefulWidget {
  const PhotoPurchaseBar({
    super.key,
    required this.selection,
    required this.onCheckout,
    this.isBusy = false,
  });

  final PhotoSelection selection;
  final VoidCallback onCheckout;
  final bool isBusy;

  @override
  State<PhotoPurchaseBar> createState() => _PhotoPurchaseBarState();
}

class _PhotoPurchaseBarState extends State<PhotoPurchaseBar> {
  /// What this basket really costs, and why that is not the sum of the badges.
  /// Shared with the viewer's selection panel so the two cannot quote
  /// different prices for the same photos — see [AppStoreTotal].
  late final AppStoreTotal _amount = AppStoreTotal(widget.selection);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// The free-photos line belongs to the review screen only. Browsing an album
  /// saves nothing automatically — the person picked what they wanted — so
  /// claiming otherwise there would be a promise the button does not keep.
  bool get _announcesFreeSaves => widget.selection.reviewMode;

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final selection = widget.selection;
    final isBusy = widget.isBusy;
    final onCheckout = widget.onCheckout;

    return ListenableBuilder(
      // Both: the selection changes what is in the basket, the amount changes
      // what it costs, and either moving has to redraw the button.
      listenable: Listenable.merge([selection, _amount]),
      builder: (context, _) {
        // Nothing selected at all — every match was marked "not me". There is
        // no action left, so the bar gets out of the way rather than offering
        // a button that would do nothing.
        if (!selection.hasAnything) return const SizedBox.shrink();

        final paid = selection.paidCount;
        final free = selection.freeCount;
        final photoWord = paid == 1 ? 'photo' : 'photos';

        return Container(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg.w,
            AppSpacing.md.h,
            AppSpacing.lg.w,
            AppSpacing.lg.h,
          ),
          decoration: BoxDecoration(
            color: ext.homeBackground,
            // Lifts the bar off a grid that scrolls underneath it.
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppButton(
                  label: paid > 0
                      ? 'Get $paid $photoWord – ${_amount.total}'
                      // Only free photos left to save, so the button says so
                      // rather than quoting GHS 0.00.
                      : 'Save ${free == 1 ? 'photo' : '$free photos'}',
                  onPressed: isBusy ? null : onCheckout,
                  isLoading: isBusy,
                  fullWidth: true,
                  borderRadius: AppRadius.pill,
                ),
                // Why the button does not say what the badges add up to. Only
                // on the App Store rail, and only once the real figure is on
                // screen — explaining a surcharge that is not shown yet would
                // be a warning about nothing.
                if (paid > 0 && _amount.note != null) ...[
                  SizedBox(height: AppSpacing.sm.h),
                  Text(
                    _amount.note!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ext.searchHintColor,
                      fontSize: 12.sp,
                    ),
                  ),
                ],
                if (_announcesFreeSaves && free > 0 && paid > 0) ...[
                  SizedBox(height: AppSpacing.sm.h),
                  Text(
                    '$free free ${free == 1 ? 'photo' : 'photos'} saved automatically',
                    style: TextStyle(
                      color: ext.searchHintColor,
                      fontSize: 12.sp,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
