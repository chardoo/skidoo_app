import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/common/widgets/app_button.dart';
import 'package:jperg_app/core/theme/app_radius.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/purchase/app_store_total.dart';
import 'package:jperg_app/core/purchase/photo_selection.dart';
import 'package:jperg_app/core/purchase/selected_photos_strip.dart';

/// The viewer's running total: "3 photos selected", a Clear, the thumbnails,
/// and the button that buys them.
///
/// The thumbnail row is the part that earns its place. In the album the grid
/// is the evidence of what is selected; here a single photo fills the screen,
/// so without this the count is a number with nothing behind it and the only
/// way to check what is in it is to leave.
///
/// The price comes from [AppStoreTotal], which is also what the album's
/// purchase bar uses. On an iPhone the charge is not the sum of the badges —
/// Apple sells fixed price points and takes a commission — and these two
/// buttons showing different numbers for the same basket is the one difference
/// between them that would matter.
class FoundSelectionPanel extends StatefulWidget {
  const FoundSelectionPanel({
    super.key,
    required this.selection,
    required this.onCheckout,
    this.isBusy = false,
  });

  final PhotoSelection selection;
  final VoidCallback onCheckout;

  /// A payment is being opened. The button holds still rather than letting a
  /// second press start a second checkout.
  final bool isBusy;

  static const _thumb = 64.0;

  @override
  State<FoundSelectionPanel> createState() => _FoundSelectionPanelState();
}

class _FoundSelectionPanelState extends State<FoundSelectionPanel> {
  late final AppStoreTotal _amount = AppStoreTotal(widget.selection);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final selection = widget.selection;
    final isBusy = widget.isBusy;
    final onCheckout = widget.onCheckout;

    return ListenableBuilder(
      // Both: what is in the basket, and what it costs.
      listenable: Listenable.merge([selection, _amount]),
      builder: (context, _) {
        final paid = selection.paid;
        if (paid.isEmpty) return SizedBox(height: 88.h);

        final photoWord = paid.length == 1 ? 'photo' : 'photos';

        return Container(
          padding: EdgeInsets.fromLTRB(AppSpacing.lg.w, AppSpacing.sm.h,
              AppSpacing.lg.w, AppSpacing.md.h),
          decoration: BoxDecoration(
            color: ext.cardSurface,
            borderRadius:
                BorderRadius.vertical(top: Radius.circular(AppRadius.lg.r)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Grab handle. Decorative — the panel does not drag — but it
                // is what the design draws and it reads as "this is a layer
                // over the photo" rather than a fixed part of the chrome.
                Container(
                  width: 32.w,
                  height: 3.h,
                  decoration: BoxDecoration(
                    color: ext.searchHintColor.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(AppRadius.pill.r),
                  ),
                ),
                SizedBox(height: AppSpacing.md.h),
                SelectedPhotosStrip(
                  photos: paid,
                  onClear: selection.clear,
                  thumbSize: FoundSelectionPanel._thumb,
                ),
                SizedBox(height: AppSpacing.md.h),
                AppButton(
                  label: 'Get ${paid.length} $photoWord – ${_amount.total}',
                  onPressed: isBusy ? null : onCheckout,
                  isLoading: isBusy,
                  fullWidth: true,
                  borderRadius: AppRadius.pill,
                ),
                // Why the button does not say what the badges add up to. Only
                // on the App Store rail, and only once the real figure is on
                // screen — explaining a surcharge that is not shown yet would
                // be a warning about nothing.
                if (_amount.note != null) ...[
                  SizedBox(height: AppSpacing.xs.h),
                  Text(
                    _amount.note!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ext.searchHintColor,
                      fontSize: 11.sp,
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
