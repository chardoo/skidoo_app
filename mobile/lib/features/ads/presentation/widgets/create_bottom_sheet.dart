import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/core/theme/app_typography.dart';
import 'package:jperg_app/features/admin/data/repositories/app_config_repository.dart';
import 'package:jperg_app/features/ads/campaigns_enabled.dart';
import 'package:jperg_app/features/ads/presentation/pages/campaign_wizard_page.dart';
import 'package:jperg_app/features/ads/presentation/pages/create_request_flow.dart';
import 'package:jperg_app/core/theme/app_radius.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_icons.dart';

class CreateBottomSheet extends StatelessWidget {
  const CreateBottomSheet({super.key, this.isWeb = false});

  /// When true the sheet renders as a centred card (for the web dialog)
  /// instead of a bottom-anchored sheet with a drag handle.
  final bool isWeb;

  static void show(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const CreateBottomSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Watched rather than read: the sheet can be open when the switch moves,
    // and an option that no longer exists must not stay tappable. See
    // [CampaignsSwitch].
    return CampaignsSwitch(
      builder: (context, campaigns) => _build(context, campaigns),
    );
  }

  Widget _build(BuildContext context, bool campaignsEnabled) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    final cfg = AppConfigRepository.current;

    return Container(
      decoration: BoxDecoration(
        color: ext.homeBackground,
        borderRadius: isWeb
            ? BorderRadius.circular(AppRadius.xxl.r)
            : BorderRadius.vertical(top: Radius.circular(24.r)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20.w, 0, 20.w, 20.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Drag handle (mobile) / close button (web) ───────────────
              if (isWeb)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: EdgeInsets.only(top: AppSpacing.sm.h, right: 0),
                    child: IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: AppSvgIcon(AppIcons.closeMd,
                          color: ext.searchHintColor, size: 22.sp),
                      tooltip: 'Close',
                    ),
                  ),
                )
              else
                Center(
                  child: Container(
                    margin: EdgeInsets.symmetric(vertical: AppSpacing.md.h),
                    width: 36.w,
                    height: 4.h,
                    decoration: BoxDecoration(
                      color: ext.searchHintColor.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2.r),
                    ),
                  ),
                ),

              // ── Title ────────────────────────────────────────────────────
              Text(
                'Create',
                style: TextStyle(
                  color: ext.greetingColor,
                  fontFamily: AppTypography.displayFontFamily,
                  fontSize: 22.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: AppSpacing.xs.h),
              Text(
                'What would you like to post?',
                style: TextStyle(
                  color: ext.searchHintColor,
                  fontSize: 14.sp,
                ),
              ),
              SizedBox(height: AppSpacing.xl.h),

              // ── Option: Post a Request (only when requestsEnabled) ────────
              if (cfg.requestsEnabled) ...[
                _CreateOption(
                  icon: Icons.edit_note_rounded,
                  iconColor: ext.infoBlue,
                  iconBgColor: ext.infoBlue.withValues(alpha: 0.12),
                  title: 'Request a photographer',
                  subtitle: 'Free  ·  Live straight away',
                  description: 'Book coverage for an event.',
                  badgeLabel: 'Free',
                  badgeColor: const Color(0xFF10B981),
                  ext: ext,
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CreateRequestFlow(),
                      ),
                    );
                  },
                ),
                if (campaignsEnabled) SizedBox(height: AppSpacing.md.h),
              ],

              // ── Option: Create Campaign (only when campaigns are on) ──────
              // if (campaignsEnabled)
              //   _CreateOption(
              //     icon: Icons.rocket_launch_rounded,
              //     iconColor: ext.accentGold,
              //     iconBgColor: ext.accentGold.withValues(alpha: 0.12),
              //     title: 'Start a campaign',
              //     subtitle: 'Paid  ·  More reach  ·  5 steps',
              //     description: 'Run a targeted ad to reach the right audience.',
              //     badgeLabel: 'Boosted',
              //     badgeColor: ext.accentGold,
              //     ext: ext,
              //     onTap: () {
              //       Navigator.of(context).pop();
              //       Navigator.of(context).push(
              //         MaterialPageRoute(
              //           builder: (_) => const CampaignWizardPage(),
              //         ),
              //       );
              //     },
              //   ),

              SizedBox(height: AppSpacing.sm.h),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Single option card ────────────────────────────────────────────────────────

class _CreateOption extends StatelessWidget {
  const _CreateOption({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.badgeLabel,
    required this.badgeColor,
    required this.ext,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String subtitle;
  final String description;
  final String badgeLabel;
  final Color badgeColor;
  final AppThemeExtension ext;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
        button: true,
        label: title,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.all(AppSpacing.lg.w),
            decoration: BoxDecoration(
              color: ext.cardSurface,
              borderRadius: BorderRadius.circular(AppRadius.lg.r),
              border: Border.all(
                color: ext.searchHintColor.withValues(alpha: 0.1),
                width: 0.8,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Icon
                Container(
                  width: 48.w,
                  height: 48.w,
                  decoration: BoxDecoration(
                    color: iconBgColor,
                    borderRadius: BorderRadius.circular(14.r),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, color: iconColor, size: 24.sp),
                ),
                SizedBox(width: 14.w),

                // Text block
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Flexible, because the badge beside it is fixed and
                          // "Request a photographer" is long: on a narrow phone
                          // — or at a large accessibility text size — an
                          // unconstrained title takes the badge off the edge of
                          // the card rather than ellipsing.
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ext.greetingColor,
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          SizedBox(width: AppSpacing.sm.w),
                          Container(
                            padding: EdgeInsets.symmetric(
                                horizontal: 7.w, vertical: 2.h),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.12),
                              borderRadius:
                                  BorderRadius.circular(AppRadius.xl.r),
                              border: Border.all(
                                color: badgeColor.withValues(alpha: 0.35),
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              badgeLabel,
                              style: TextStyle(
                                color: badgeColor,
                                fontSize: 9.sp,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: ext.searchHintColor,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(height: 6.h),
                      Text(
                        description,
                        style: TextStyle(
                          color: ext.greetingColor.withValues(alpha: 0.65),
                          fontSize: 12.sp,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),

                // Chevron
                AppSvgIcon(
                  AppIcons.chevronRight,
                  color: ext.searchHintColor,
                  size: 20.sp,
                ),
              ],
            ),
          ),
        ));
  }
}
