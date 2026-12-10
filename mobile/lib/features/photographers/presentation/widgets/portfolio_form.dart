import 'package:flutter/material.dart';
import 'package:jperg_app/core/common/widgets/xfile_image.dart';
import 'package:jperg_app/core/widgets/jperg_image.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';
import 'package:jperg_app/core/constants/photography_specialties.dart';
import 'package:jperg_app/core/purchase/money.dart';
import 'package:jperg_app/core/utils/image_pick.dart';
import 'package:jperg_app/core/utils/snackbar_utils.dart';
import 'package:jperg_app/core/theme/app_theme_extension.dart';
import 'package:jperg_app/features/photographers/domain/usecases/get_photographer_samples_usecase.dart';
import 'package:jperg_app/features/photographers/presentation/widgets/location_parts.dart';
import 'package:jperg_app/features/settings/data/profile_options.dart';
import 'package:jperg_app/models/photographer/photographer_sample.dart';
import 'package:jperg_app/core/theme/app_radius.dart';
import 'package:jperg_app/core/theme/app_spacing.dart';
import 'package:jperg_app/core/theme/app_icons.dart';

/// Minimum sample-work photos required, matching the design ("min. 4
/// photos") and used by both callers to gate their primary action.
const kMinSamplePhotos = 4;

/// Current snapshot of the form — handed to [PortfolioForm.onChanged] on
/// every edit so the caller (onboarding step or Account-section edit page)
/// always has the latest state without needing imperative access.
class PortfolioFormData {
  const PortfolioFormData({
    this.newProfilePhoto,
    this.newStudioImage,
    required this.name,
    required this.bio,
    required this.location,
    required this.countryCode,
    required this.specialties,
    required this.keptExistingSamples,
    required this.newSampleFiles,
  });

  /// Newly picked profile photo, if the user changed it this session —
  /// uploaded separately via `POST /photographer/profile/{id}/photo`.
  final XFile? newProfilePhoto;

  /// Newly picked studio cover photo — a second, independent image from the
  /// personal avatar, uploaded via
  /// `POST /photographer/profile/{id}/studio-image`.
  final XFile? newStudioImage;
  final String name;
  final String bio;

  /// "Accra, Ghana". Shown under the name everywhere a photographer appears in
  /// the request flow — and unsettable until now, which is why all 24
  /// photographers had an empty one.
  final String location;

  /// The country half, on its own, as an ISO code — null when none is chosen.
  ///
  /// Carried separately as well as inside [location] because the two are read
  /// by different things. The line is what a card prints; the code is what the
  /// request board gates on (`User.country_code`), and a country only ever
  /// spelled inside a sentence is a country nothing can filter by. This form
  /// knew which country had been picked and threw the answer away.
  final String? countryCode;

  final Set<String> specialties;

  /// Samples fetched from the server (edit mode) that haven't been removed
  /// locally. The caller decides whether to actually delete removed ones.
  final List<PhotographerSample> keptExistingSamples;

  /// Newly picked sample files, not yet uploaded.
  final List<XFile> newSampleFiles;

  int get totalSampleCount =>
      keptExistingSamples.length + newSampleFiles.length;
  bool get meetsMinimumSamples => totalSampleCount >= kMinSamplePhotos;
}

/// Shared "Set up your portfolio" form fields — profile photo, studio name,
/// bio, specialties, and a sample-work grid. Used both by the onboarding
/// step (empty initial state) and the Account-section edit page (prefilled
/// from `GET /photographer/profile` + `GET /photographer/samples`) so the
/// two surfaces can never drift apart.
class PortfolioForm extends StatefulWidget {
  const PortfolioForm({
    super.key,
    required this.onChanged,
    this.initialProfilePhotoUrl,
    this.initialStudioImageUrl,
    this.initialName = '',
    this.initialBio = '',
    this.initialLocation = '',
    this.initialCountryCode,
    this.initialSpecialties = const {},
    this.initialSamples = const [],
  });

  final ValueChanged<PortfolioFormData> onChanged;
  final String? initialProfilePhotoUrl;
  final String? initialStudioImageUrl;
  final String initialName;
  final String initialBio;
  final String initialLocation;

  /// The country already on the account, for when [initialLocation] does not
  /// name one.
  ///
  /// Somebody arriving here from signup has a country on their account and an
  /// empty `location`, so parsing the country out of the line was the one way
  /// of answering the question that could not work for them: the dropdown
  /// opened empty, and a city typed under it composed to a line with no
  /// country in it at all. The stored line still wins where it has one — it is
  /// the more specific statement, and it is what the rest of the app prints.
  final String? initialCountryCode;

  final Set<String> initialSpecialties;
  final List<PhotographerSample> initialSamples;

  @override
  State<PortfolioForm> createState() => _PortfolioFormState();
}

class _PortfolioFormState extends State<PortfolioForm> {
  late final TextEditingController _nameCtrl =
      TextEditingController(text: widget.initialName);
  late final TextEditingController _bioCtrl =
      TextEditingController(text: widget.initialBio);

  /// The city half only. The country is picked, never typed — see
  /// [_composedLocation].
  late final TextEditingController _cityCtrl =
      TextEditingController(text: cityOf(widget.initialLocation));

  /// ISO code of the picked country, or null when nothing is chosen yet.
  ///
  /// The stored line first, the account's own country behind it — and only a
  /// country this form actually offers, so a code the dropdown has no item for
  /// leaves it unset rather than throwing on build.
  late String? _countryCode = countryCodeOf(widget.initialLocation) ??
      (kCountryOptions.containsKey(widget.initialCountryCode)
          ? widget.initialCountryCode
          : null);
  late final Set<String> _specialties = {...widget.initialSpecialties};
  late List<PhotographerSample> _keptExisting = [...widget.initialSamples];
  final List<XFile> _newSamples = [];
  XFile? _newProfilePhoto;
  XFile? _newStudioImage;

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_notify);
    _bioCtrl.addListener(_notify);
    _cityCtrl.addListener(_notify);
    // Let the caller see the initial snapshot too (e.g. to know whether the
    // min-samples gate is already met when prefilled in edit mode).
    WidgetsBinding.instance.addPostFrameCallback((_) => _notify());
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  /// Still one "City, Country" string on the way out.
  ///
  /// The field was split in the UI, not in the record: `location` is a single
  /// column and the profile, the search index and every card that prints it
  /// read it as one line. Splitting the stored value would have been a
  /// migration and four read sites; splitting the *input* is what was wrong.
  String get _composedLocation =>
      composeLocation(city: _cityCtrl.text, countryCode: _countryCode);

  void _notify() {
    widget.onChanged(PortfolioFormData(
      newProfilePhoto: _newProfilePhoto,
      newStudioImage: _newStudioImage,
      name: _nameCtrl.text.trim(),
      bio: _bioCtrl.text.trim(),
      location: _composedLocation,
      countryCode: _countryCode,
      specialties: _specialties,
      keptExistingSamples: _keptExisting,
      newSampleFiles: _newSamples,
    ));
  }

  Future<void> _pickProfilePhoto() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null) return;
    setState(() => _newProfilePhoto = picked);
    _notify();
  }

  Future<void> _pickStudioImage() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null) return;
    setState(() => _newStudioImage = picked);
    _notify();
  }

  /// Adds to a batch rather than replacing one, so the cap is on what has piled
  /// up across taps — not on any single trip to the gallery. All of it goes up
  /// in one inline request when the form is saved.
  Future<void> _addSamplePhotos() async {
    final remaining = UploadSamplesUseCase.maxPerUpload - _newSamples.length;
    if (remaining <= 0) {
      AppSnackBar.error(
        context,
        'You can add up to ${UploadSamplesUseCase.maxPerUpload} photos at a '
        'time. Save these first, then add more.',
      );
      return;
    }

    final picked = await pickImagesUpTo(ImagePicker(), limit: remaining);
    if (picked.isEmpty) return;
    setState(() => _newSamples.addAll(picked));
    _notify();
  }

  void _removeExistingSample(PhotographerSample sample) {
    setState(() =>
        _keptExisting = _keptExisting.where((s) => s.id != sample.id).toList());
    _notify();
  }

  void _removeNewSample(XFile file) {
    setState(() => _newSamples.remove(file));
    _notify();
  }

  void _toggleSpecialty(String tag) {
    setState(() {
      if (!_specialties.remove(tag)) _specialties.add(tag);
    });
    _notify();
  }

  @override
  Widget build(BuildContext context) {
    final ext = Theme.of(context).extension<AppThemeExtension>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Semantics(
            button: true,
            label: 'Change profile photo',
            child: GestureDetector(
              onTap: _pickProfilePhoto,
              child: _ProfilePhotoPicker(
                ext: ext,
                localFile: _newProfilePhoto,
                networkUrl: widget.initialProfilePhotoUrl,
              ),
            ),
          ),
        ),
        SizedBox(height: AppSpacing.xl.h),
        _FieldLabel('Studio cover photo (optional)', ext: ext),
        SizedBox(height: AppSpacing.sm.h),
        Semantics(
          button: true,
          label: 'Change studio cover photo',
          child: GestureDetector(
            onTap: _pickStudioImage,
            child: _StudioImagePicker(
              ext: ext,
              localFile: _newStudioImage,
              networkUrl: widget.initialStudioImageUrl,
            ),
          ),
        ),
        SizedBox(height: AppSpacing.xxl.h),
        // One name, whether somebody works under their own or a studio's. The
        // label said "Studio name" and the hint said "Username", for a field
        // that is simply what the account is called — and the server held it
        // in two columns to match. See the backend's app/utils/account_name.py.
        _FieldLabel('Name', ext: ext),
        SizedBox(height: 6.h),
        _TextInput(
          controller: _nameCtrl,
          hint: 'e.g. Mensah Studios',
          ext: ext,
        ),
        SizedBox(height: AppSpacing.lg.h),
        // Two controls, because the two halves are not the same kind of
        // answer. There is no list of every town worth offering, so a city is
        // typed; there is exactly one list of countries, so a country is
        // picked. As one "City, Country" box this collected "accra gh",
        // "Accra,Ghana" and "Ghana" with no city at all, and nothing
        // downstream could tell which country any of those meant.
        _FieldLabel('City', ext: ext),
        SizedBox(height: AppSpacing.sm.h),
        _TextInput(
          controller: _cityCtrl,
          hint: 'e.g. Accra',
          ext: ext,
        ),
        SizedBox(height: AppSpacing.lg.h),
        _FieldLabel('Country', ext: ext),
        SizedBox(height: AppSpacing.sm.h),
        _CountryInput(
          value: _countryCode,
          ext: ext,
          onChanged: (code) => setState(() {
            _countryCode = code;
            _notify();
          }),
        ),
        SizedBox(height: AppSpacing.sm.h),
        // What the country decides besides the board.
        //
        // **Nobody is asked to pick a currency.** A creator says where they
        // are and their photographs are priced and their earnings counted in
        // that country's money — so the one place that has to say so is here,
        // under the control that sets it. Said out loud rather than left to
        // be discovered on a payout: a photographer who uploads thinking in
        // naira and is credited in cedis finds out when the money is already
        // wrong.
        //
        // Dollars for a country this platform has no currency for, which is
        // also the answer before anybody has set a country at all.
        Text(
          'Prices and earnings in '
          '${Money.symbolOf(Money.forCreatorIn(_countryCode))} '
          '${Money.forCreatorIn(_countryCode)}',
          style: TextStyle(
            fontSize: 12.sp,
            color: ext.searchHintColor,
          ),
        ),
        SizedBox(height: AppSpacing.lg.h),

        _FieldLabel('Bio summary', ext: ext),
        SizedBox(height: 6.h),
        _TextInput(
            controller: _bioCtrl,
            hint: 'Tell people about your work',
            ext: ext,
            maxLines: 4),
        SizedBox(height: AppSpacing.xl.h),
        _FieldLabel('Specialties', ext: ext),
        SizedBox(height: AppSpacing.sm.h),
        Wrap(
          spacing: 8.w,
          runSpacing: 8.h,
          children: kPhotographySpecialties.map((tag) {
            final selected = _specialties.contains(tag);
            return Semantics(
              button: true,
              selected: selected,
              label: tag,
              child: GestureDetector(
                onTap: () => _toggleSpecialty(tag),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(
                      horizontal: 14.w, vertical: AppSpacing.sm.h),
                  decoration: BoxDecoration(
                    color: selected ? ext.accentGold : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.xl.r),
                    border: Border.all(
                      color: selected
                          ? ext.accentGold
                          : ext.searchHintColor.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      color: selected ? Colors.white : ext.searchHintColor,
                      fontSize: 12.sp,
                      fontWeight:
                          selected ? FontWeight.w500 : FontWeight.normal,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        SizedBox(height: AppSpacing.xl.h),
        _FieldLabel('Sample work (min. $kMinSamplePhotos photos)', ext: ext),
        SizedBox(height: AppSpacing.sm.h),
        Wrap(
          spacing: 10.w,
          runSpacing: 10.h,
          children: [
            for (final sample in _keptExisting)
              _SampleThumb(
                ext: ext,
                image: JpergImage(imageUrl: sample.url, fit: BoxFit.cover),
                onRemove: () => _removeExistingSample(sample),
              ),
            for (final file in _newSamples)
              _SampleThumb(
                ext: ext,
                image: XFileImage(file, fit: BoxFit.cover),
                onRemove: () => _removeNewSample(file),
              ),
            Semantics(
              button: true,
              label: 'Add sample photos',
              child: GestureDetector(
                onTap: _addSamplePhotos,
                child: Container(
                  width: 72.w,
                  height: 72.w,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10.r),
                    border: Border.all(
                        color: ext.accentGold.withValues(alpha: 0.5),
                        width: 1.2),
                  ),
                  child: AppSvgIcon(AppIcons.add, color: ext.accentGold),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text, {required this.ext});
  final String text;
  final AppThemeExtension ext;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
          color: ext.greetingColor,
          fontSize: 14.sp,
          fontWeight: FontWeight.w500),
    );
  }
}

/// A country, chosen from the one list there is.
///
/// Deliberately not a text field with suggestions: whatever is stored here is
/// matched against country codes elsewhere, and a typed country is a value
/// nothing matches. Drawn to sit beside [_TextInput] so the pair reads as one
/// location control rather than two unrelated widgets.
class _CountryInput extends StatelessWidget {
  const _CountryInput({
    required this.value,
    required this.onChanged,
    required this.ext,
  });

  final String? value;
  final ValueChanged<String?> onChanged;
  final AppThemeExtension ext;

  @override
  Widget build(BuildContext context) {
    // A stored country the list no longer offers would throw rather than
    // render, so it falls back to no selection — the same guard the profile
    // form's dropdown makes.
    final current =
        value != null && kCountryOptions.containsKey(value) ? value : null;

    return DropdownButtonFormField<String>(
      initialValue: current,
      isExpanded: true,
      dropdownColor: ext.cardSurface,
      style: TextStyle(color: ext.greetingColor, fontSize: 14.sp),
      hint: Text(
        'Select a country',
        style: TextStyle(color: ext.searchHintColor, fontSize: 14.sp),
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: ext.searchFieldFill,
        contentPadding:
            EdgeInsets.symmetric(horizontal: 14.w, vertical: AppSpacing.md.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md.r),
          borderSide: BorderSide.none,
        ),
      ),
      items: [
        for (final entry in kCountryOptions.entries)
          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
      ],
      onChanged: onChanged,
    );
  }
}

class _TextInput extends StatelessWidget {
  const _TextInput({
    required this.controller,
    required this.hint,
    required this.ext,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String hint;
  final AppThemeExtension ext;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    // SelectionContainer.disabled works around a Flutter framework bug
    // (`!_selectionStartsInScrollable` assertion, flutter/flutter#111690) —
    // a TextField's own selection-drag machinery conflicts with the
    // ancestor Scrollable's edge-autoscroll-on-selection delegate. This
    // field always sits inside a scrollable (OnboardingStepScaffold or
    // PortfolioEditPage's own SingleChildScrollView), so it always needs
    // this to avoid crashing on a long-press text selection.
    return SelectionContainer.disabled(
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        style: TextStyle(color: ext.greetingColor, fontSize: 14.sp),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: ext.searchHintColor, fontSize: 14.sp),
          filled: true,
          fillColor: ext.searchFieldFill,
          contentPadding:
              EdgeInsets.symmetric(horizontal: 14.w, vertical: AppSpacing.md.h),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadius.md.r),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

class _ProfilePhotoPicker extends StatelessWidget {
  const _ProfilePhotoPicker(
      {required this.ext, this.localFile, this.networkUrl});
  final AppThemeExtension ext;
  final XFile? localFile;
  final String? networkUrl;

  @override
  Widget build(BuildContext context) {
    final size = 88.w;
    Widget content;
    if (localFile != null) {
      content = ClipOval(
        child: XFileImage(localFile!,
            fit: BoxFit.cover, width: size, height: size),
      );
    } else if (networkUrl != null && networkUrl!.isNotEmpty) {
      content = ClipOval(
        child: JpergImage(
            imageUrl: networkUrl!,
            fit: BoxFit.cover,
            width: size,
            height: size,
            logicalWidth: size),
      );
    } else {
      content =
          Icon(Icons.add_a_photo_outlined, color: ext.accentGold, size: 28.sp);
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
            color: ext.accentGold.withValues(alpha: 0.6),
            width: 1.5,
            style: BorderStyle.solid),
      ),
      child: content,
    );
  }
}

class _StudioImagePicker extends StatelessWidget {
  const _StudioImagePicker(
      {required this.ext, this.localFile, this.networkUrl});
  final AppThemeExtension ext;
  final XFile? localFile;
  final String? networkUrl;

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (localFile != null) {
      content =
          XFileImage(localFile!, fit: BoxFit.cover, width: double.infinity);
    } else if (networkUrl != null && networkUrl!.isNotEmpty) {
      content = JpergImage(
          imageUrl: networkUrl!, fit: BoxFit.cover, width: double.infinity);
    } else {
      content = Center(
        child: Icon(Icons.add_photo_alternate_outlined,
            color: ext.accentGold, size: 28.sp),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md.r),
      child: Container(
        height: 110.h,
        width: double.infinity,
        decoration: BoxDecoration(
          color: ext.searchFieldFill,
          borderRadius: BorderRadius.circular(AppRadius.md.r),
          border: Border.all(color: ext.accentGold.withValues(alpha: 0.4)),
        ),
        child: content,
      ),
    );
  }
}

class _SampleThumb extends StatelessWidget {
  const _SampleThumb(
      {required this.ext, required this.image, required this.onRemove});
  final AppThemeExtension ext;
  final Widget image;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final size = 72.w;
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10.r),
          child: SizedBox(width: size, height: size, child: image),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: Semantics(
            button: true,
            label: 'Remove photo',
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: const BoxDecoration(
                    color: Colors.black54, shape: BoxShape.circle),
                child: AppSvgIcon(AppIcons.closeMd,
                    color: Colors.white, size: 12.sp),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
