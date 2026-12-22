import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:noted_core/noted_core.dart';

/// Minimal, zero-dependency localization supporting English (LTR) and Arabic (RTL).
class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ar'),
  ];

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static AppLocalizations of(BuildContext context) {
    final instance =
        Localizations.of<AppLocalizations>(context, AppLocalizations);
    assert(instance != null, 'AppLocalizations not found in widget tree.');
    return instance!;
  }

  bool get _isArabic => locale.languageCode == 'ar';

  String _t(String en, String ar) => _isArabic ? ar : en;

  String get appTitle => _t('Noted', 'نوتد');
  String get milestoneBadge => _t('v0.1.0-beta.2', 'v0.1.0-beta.2');
  String get notebooksHeader => _t('Notebooks', 'الدفاتر');
  String get notesHeader => _t('Notes', 'الملاحظات');
  String get newNoteTooltip => _t('New empty note', 'ملاحظة فارغة جديدة');
  String get newNotebookTooltip => _t('New notebook', 'دفتر جديد');
  String get openSidebarTooltip => _t('Show sidebar', 'إظهار القائمة');
  String get closeSidebarTooltip => _t('Hide sidebar', 'إخفاء القائمة');
  String get settingsTooltip => _t('Settings', 'الإعدادات');
  String get settingsTitle => _t('Settings', 'الإعدادات');
  String get settingsWritingSection =>
      _t('Writing & Input', 'الكتابة والإدخال');
  String get settingsPaperSection =>
      _t('Paper & Dark Mode', 'الورق والوضع الداكن');
  String get settingsAppearanceSection =>
      _t('Appearance & Language', 'المظهر واللغة');
  String get settingsDiagnosticsSection => _t('Diagnostics', 'التشخيص');
  String get autoSaveTitle => _t('Auto-save notes', 'الحفظ التلقائي للملاحظات');
  String get autoSaveSubtitle => _t(
        'Saves changes locally after you pause writing.',
        'يحفظ التغييرات محلياً بعد التوقف عن الكتابة.',
      );
  String get longPressWheelTitle =>
      _t('Long-press quick wheel', 'عجلة الاختصارات بالضغط المطوّل');
  String get longPressWheelSubtitle => _t(
        'Hold still on the canvas to change ink color, tools, or import.',
        'اضغط مطولاً على اللوحة لتغيير اللون أو الأداة أو الاستيراد.',
      );
  String get invertedStylusTitle =>
      _t('Inverted stylus erases', 'قلب القلم للممحاة');
  String get invertedStylusSubtitle => _t(
        'Uses the eraser end when exposed by the OS and stylus.',
        'يستخدم طرف الممحاة عند دعم النظام والقلم.',
      );
  String get paperModeFollowTheme =>
      _t('Follow theme', 'تبعاً للسمة');
  String get paperModeAlwaysWhite =>
      _t('White paper', 'ورق أبيض');
  String get paperModeSubtitle => _t(
        'In dark paper mode, dark ink displays as crisp light ink without changing exported files.',
        'في الوضع الداكن يظهر الحبر الداكن فاتحاً دون تغيير الملفات المصدّرة.',
      );
  String get keepAssetsWhiteTitle =>
      _t('Keep PDFs & images on white paper', 'إبقاء PDF والصور على ورق أبيض');
  String get keepAssetsWhiteSubtitle => _t(
        'Prevents dark-mode inversion on imported documents.',
        'يمنع عكس ألوان المستندات المستوردة في الوضع الداكن.',
      );
  String get themeSystem => _t('System', 'النظام');
  String get themeLight => _t('Light', 'فاتح');
  String get themeDark => _t('Dark', 'داكن');
  String get showStylusProbeTitle =>
      _t('Show stylus diagnostics panel', 'إظهار لوحة فحص القلم');
  String get savingBadge => _t('Saving…', 'جارٍ الحفظ…');
  String get savedBadge => _t('Saved', 'محفوظ');
  String get exportMenuTooltip => _t('Export', 'تصدير');
  String get exportBackupNoted =>
      _t('Export .noted backup', 'تصدير نسخة ‎.noted');
  String get dismissTooltip => _t('Dismiss', 'إغلاق');
  String get quickMenuTitle => _t('Quick Menu', 'قائمة سريعة');
  String get quickMenuClose => _t('Close', 'إغلاق');
  String get quickMenuImport => _t('Import', 'استيراد');
  String get quickMenuAddPage => _t('Add page', 'صفحة جديدة');
  String get toggleThemeTooltip => _t('Switch theme', 'تبديل السمة');
  String get toggleLocaleTooltip => _t('Switch language', 'تغيير اللغة');
  String get retryAction => _t('Retry', 'إعادة المحاولة');

  String get loadingWorkspace =>
      _t('Loading local library…', 'جارٍ تحميل المكتبة المحلية…');
  String get errorWorkspace =>
      _t('Could not load local library.', 'تعذّر تحميل المكتبة المحلية.');
  String get emptyNotebooks => _t('No notebooks yet.', 'لا توجد دفاتر بعد.');
  String get emptyNotesInNotebook => _t(
        'This notebook has no notes yet.',
        'لا توجد ملاحظات في هذا الدفتر بعد.',
      );
  String get noNoteSelected => _t(
        'Select or create a note to open the canvas.',
        'اختر ملاحظة أو أنشئ واحدة لفتح اللوحة.',
      );

  String newNoteTitle(int number) =>
      _t('Untitled Note $number', 'ملاحظة بلا عنوان $number');
  String newNotebookTitle(int number) => _t('Notebook $number', 'دفتر $number');
  String get restoredNotebookDefaultName => _t('Restored', 'المستعادة');

  String pageAndStrokeMeta(int pages, int strokes) => _t(
        '$pages pages · $strokes strokes',
        '$pages صفحات · $strokes خطوط',
      );

  // Search, tags, and trash organization
  String get searchPlaceholder =>
      _t('Search notes or tags…', 'ابحث في الملاحظات أو الوسوم…');
  String get clearSearchTooltip => _t('Clear search', 'مسح البحث');
  String get noSearchMatches =>
      _t('No matching notes found.', 'لم يتم العثور على ملاحظات مطابقة.');
  String get allTagsFilter => _t('All', 'الكل');
  String get trashLabel => _t('Trash', 'سلة المهملات');
  String get trashEmpty => _t('Trash is empty.', 'سلة المهملات فارغة.');
  String get emptyTrashAction => _t('Empty trash', 'إفراغ السلة');
  String get actionMoreTooltip => _t('More actions', 'إجراءات إضافية');
  String get actionRename => _t('Rename', 'إعادة التسمية');
  String get actionEditTags => _t('Edit tags', 'تعديل الوسوم');
  String get actionMoveUp => _t('Move up', 'تحريك لأعلى');
  String get actionMoveDown => _t('Move down', 'تحريك لأسفل');
  String get actionMoveToNotebook =>
      _t('Move to notebook', 'نقل إلى دفتر');
  String get actionMoveToTrash => _t('Move to trash', 'نقل إلى السلة');
  String get actionDelete => _t('Delete', 'حذف');
  String get actionRestore => _t('Restore', 'استعادة');
  String get actionDeletePermanently =>
      _t('Delete permanently', 'حذف نهائي');

  String get dialogRenameNotebookTitle =>
      _t('Rename notebook', 'إعادة تسمية الدفتر');
  String get dialogRenameNoteTitle =>
      _t('Rename note', 'إعادة تسمية الملاحظة');
  String get dialogEditTagsTitle => _t('Edit tags', 'تعديل الوسوم');
  String get dialogMoveNoteTitle => _t('Move note to…', 'نقل الملاحظة إلى…');
  String get dialogTitleLabel => _t('Title', 'العنوان');
  String get dialogTagsHint =>
      _t('Comma-separated tags (e.g. lecture, exam)', 'وسوم مفصولة بفواصل');
  String get dialogSave => _t('Save', 'حفظ');
  String get dialogCancel => _t('Cancel', 'إلغاء');
  String get dialogConfirmDeleteTitle =>
      _t('Delete permanently?', 'حذف نهائي؟');
  String get dialogConfirmDeleteBody => _t(
        'This removes the local .noted archive and cannot be undone.',
        'سيؤدي هذا إلى إزالة ملف ‎.noted المحلي ولا يمكن التراجع عنه.',
      );
  String get dialogConfirmEmptyTrashBody => _t(
        'This permanently deletes all trashed .noted archives.',
        'سيؤدي هذا إلى حذف جميع أرشيفات ‎.noted في السلة نهائياً.',
      );
  String get dialogConfirmDeleteNotebookBody => _t(
        'Notes inside this notebook will be moved to Trash.',
        'ستُنقل الملاحظات داخل هذا الدفتر إلى سلة المهملات.',
      );

  // Canvas toolbar actions
  String get toolPen => _t('Pen', 'قلم');
  String get toolHighlighter => _t('Highlighter', 'قلم تمييز');
  String get toolNavigate => _t('Navigate', 'تصفّح');
  String get toolUndo => _t('Undo', 'تراجع');
  String get toolRedo => _t('Redo', 'إعادة');
  String get toolEraser => _t('Eraser', 'ممحاة');
  String get toolLasso => _t('Selection', 'تحديد');
  String get toolExportPdf => _t('Export PDF', 'تصدير PDF');
  String get toolExportPng => _t('Export PNG', 'تصدير PNG');
  String get eraserWholeStroke => _t('Whole stroke', 'خط كامل');
  String get eraserPartial => _t('Partial', 'جزئي');
  String eraserRadiusLabel(double pt) => '${pt.round()} pt';
  String selectionCountLabel(int count) =>
      _t('$count selected', '$count محدد');
  String get selectionScaleDownTooltip => _t('Scale down', 'تصغير التحديد');
  String get selectionScaleUpTooltip => _t('Scale up', 'تكبير التحديد');
  String get selectionDuplicateTooltip => _t('Duplicate', 'تكرار التحديد');
  String get selectionDeleteTooltip => _t('Delete selected', 'حذف المحدد');
  String get selectionClearTooltip => _t('Clear selection', 'إلغاء التحديد');
  String get penButtonsSectionTitle =>
      _t('Pen Button Actions', 'إجراءات أزرار القلم');
  String get penButtonsFallbackNote => _t(
        'Bindings activate only when the active platform driver guarantees support. Unsupported or unknown actions remain accessible from the toolbar.',
        'تعمل الاختصارات فقط عندما يضمن تعريف المنصة دعمها. تظل الإجراءات غير المدعومة أو غير المعروفة متاحة عبر شريط الأدوات.',
      );
  String stylusButtonLabel(StylusButton button) {
    return switch (button) {
      StylusButton.primary => _t('Primary button', 'الزر الأساسي'),
      StylusButton.secondary => _t('Secondary button', 'الزر الثانوي'),
      StylusButton.eraserEnd => _t('Eraser end', 'طرف الممحاة'),
      StylusButton.doubleTap => _t('Pencil double-tap', 'النقر المزدوج'),
      StylusButton.squeeze => _t('Pencil squeeze', 'ضغط القلم'),
    };
  }

  String stylusActionLabel(StylusAction action) {
    return switch (action) {
      StylusAction.none => _t('None', 'بلا إجراء'),
      StylusAction.toggleEraser => _t('Toggle eraser', 'تبديل الممحاة'),
      StylusAction.switchToPreviousTool =>
        _t('Previous tool', 'الأداة السابقة'),
      StylusAction.openColorPicker => _t('Color picker', 'منتقي الألوان'),
      StylusAction.undo => _t('Undo', 'تراجع'),
      StylusAction.lassoSelect => _t('Lasso select', 'تحديد حر'),
    };
  }

  String get sampleButtonsEmptyFallback =>
      _t('Buttons: None reported', 'الأزرار: لا يوجد');
  String get toolExportPdfTooltip =>
      _t('Export note as vector PDF', 'تصدير الملاحظة كملف PDF متجهي');
  String get toolExportPngTooltip =>
      _t('Export current page as PNG image', 'تصدير الصفحة الحالية كصورة PNG');
  String get actionImportFile => _t('Import file', 'استيراد ملف');
  String get dialogImportFileTitle =>
      _t('Import PDF, image, or .noted', 'استيراد PDF أو صورة أو ‎.noted');
  String get dialogImportFileHint => _t(
        'Local path (.pdf, .png, .jpg, .jpeg, .noted)',
        'مسار محلي (‎.pdf, .png, .jpg, .jpeg, .noted)',
      );
  String get dialogImportButton => _t('Import', 'استيراد');
  String get importNoReadAccessError => _t(
        'Could not read bytes from the selected file.',
        'تعذّرت قراءة محتوى الملف المحدد.',
      );
  String get pdfBackgroundNotice => _t(
        'Original PDF is preserved verbatim inside .noted. Native PDF page preview requires platform PDFKit/PdfRenderer (planned).',
        'تم حفظ ملف PDF الأصلي بالكامل داخل ‎.noted. معاينة صفحات PDF تتطلب PDFKit/PdfRenderer الأصلي (مخطط له).',
      );
  String exportedFileSummary(String formatLabel, int bytes, String path) => _t(
        'Exported $formatLabel · $bytes bytes → $path',
        'تم تصدير $formatLabel · $bytes بايت ← $path',
      );
  String importedFileSummary(String title, int pages) => _t(
        'Imported "$title" · $pages pages',
        'تم استيراد "$title" · $pages صفحات',
      );
  String get plannedToolTooltip => _t(
        'Planned for a future milestone (not implemented yet)',
        'مخطط له في مرحلة لاحقة (غير منفّذ بعد)',
      );

  String get stylusOnlyDrawLabel => _t('Stylus only', 'القلم فقط');
  String get stylusOnlyDrawTooltip => _t(
        'Draw only with stylus; finger input pans instead (not hardware palm rejection)',
        'الرسم بالقلم فقط وتصفّح بالإصبع (ليس رفضاً عتادياً لراحة اليد)',
      );
  String get colorSwatchTooltip => _t('Ink color', 'لون الحبر');
  String widthLabel(double widthPt) => '${widthPt.toStringAsFixed(1)} pt';

  // Canvas viewport & page controls
  String get zoomInTooltip => _t('Zoom in', 'تكبير');
  String get zoomOutTooltip => _t('Zoom out', 'تصغير');
  String get zoomResetTooltip => _t('Fit page', 'ملاءمة الصفحة');
  String get previousPageTooltip => _t('Previous page', 'الصفحة السابقة');
  String get nextPageTooltip => _t('Next page', 'الصفحة التالية');
  String get addPageTooltip => _t('Add page', 'إضافة صفحة');
  String get deletePageTooltip => _t('Delete current page', 'حذف الصفحة الحالية');
  String get movePageEarlierTooltip =>
      _t('Move page earlier', 'تقديم الصفحة');
  String get movePageLaterTooltip => _t('Move page later', 'تأخير الصفحة');
  String pageIndicator(int current, int total) =>
      _t('Page $current / $total', 'صفحة $current / $total');

  // Archive & organization status messaging
  String get saveArchiveButton => _t('Save .noted', 'حفظ ‎.noted');
  String get reopenArchiveButton => _t('Reopen .noted', 'إعادة فتح ‎.noted');
  String get unsavedChangesBadge => _t('Unsaved', 'غير محفوظ');
  String get noSavedArchiveYet => _t(
        'No saved .noted archive for this note yet. Save it first.',
        'لا يوجد أرشيف ‎.noted محفوظ لهذه الملاحظة بعد. احفظها أولاً.',
      );
  String get statusMovedToTrash =>
      _t('Moved note to Trash.', 'تم نقل الملاحظة إلى السلة.');
  String get statusRestoredFromTrash =>
      _t('Restored note from Trash.', 'تمت استعادة الملاحظة من السلة.');
  String get statusDeletedPermanently =>
      _t('Deleted note permanently.', 'تم حذف الملاحظة نهائياً.');
  String get archiveActionFailedPrefix =>
      _t('Action failed:', 'فشل الإجراء:');
  String savedArchiveSummary(
    String version,
    int pages,
    int strokes,
  ) =>
      _t(
        'Saved .noted v$version · $pages pages · $strokes strokes',
        'تم حفظ ‎.noted v$version · $pages صفحات · $strokes خطوط',
      );
  String reopenedArchiveSummary(
    String version,
    int pages,
    int strokes,
  ) =>
      _t(
        'Reloaded .noted v$version · $pages pages · $strokes strokes',
        'أُعيد تحميل ‎.noted v$version · $pages صفحات · $strokes خطوط',
      );

  // Stylus input probe panel
  String get stylusProbeTitle =>
      _t('Stylus Input Probe', 'فاحص إدخال القلم');
  String get capabilitiesSectionTitle =>
      _t('Reported Platform Capabilities', 'قدرات المنصة المبلَّغ عنها');
  String get limitationsSectionTitle =>
      _t('Known Limitations', 'القيود المعروفة');
  String get lastSampleSectionTitle =>
      _t('Last Raw Pointer Sample', 'آخر عيّنة مؤشر خام');
  String get noPointerSampleYet => _t(
        'No pointer event captured yet.',
        'لم يُلتقط أي حدث مؤشر بعد.',
      );

  String get capStylusDistinction =>
      _t('Stylus vs. touch distinction', 'تمييز القلم عن اللمس');
  String get capPressure => _t('Pressure sensitivity', 'حساسية الضغط');
  String get capTilt => _t('Stylus tilt', 'ميل القلم');
  String get capHover => _t('Hover detection', 'اكتشاف التحويم');
  String get capPalmRejection =>
      _t('App-controlled palm rejection', 'رفض راحة اليد المتحكّم به');
  String get capPrimaryButton =>
      _t('Primary pen button', 'زر القلم الأساسي');
  String get capSecondaryButton =>
      _t('Secondary pen button', 'زر القلم الثانوي');
  String get capPencilGestures =>
      _t('Pencil double-tap / squeeze', 'النقر المزدوج / ضغط القلم');
  String get capPredictedPoints =>
      _t('Predicted / coalesced points', 'النقاط المتوقّعة / المجمّعة');

  String capabilityStatusLabel(StylusCapabilityStatus status) {
    return switch (status) {
      StylusCapabilityStatus.supported => _t('Supported', 'مدعوم'),
      StylusCapabilityStatus.unsupported => _t('Unsupported', 'غير مدعوم'),
      StylusCapabilityStatus.unknown => _t('Unknown / OS', 'غير معروف / نظام'),
    };
  }

  String limitationLabel(StylusLimitation limitation) {
    return switch (limitation) {
      StylusLimitation.noHardwarePalmRejectionControl => _t(
          'Raw Flutter Listener cannot control OS palm rejection; Stylus-only mode only routes touch to pan.',
          'لا يستطيع Flutter Listener الخام التحكم في رفض راحة اليد من النظام؛ وضع القلم فقط يحوّل اللمس إلى تصفّح.',
        ),
      StylusLimitation.noCoalescedOrPredictedPoints => _t(
          'Coalesced and predicted ink samples require native Android/iOS bridges (not yet implemented).',
          'تتطلب العينات المجمّعة والمتوقعة جسور Android/iOS أصلية (غير منفّذة بعد).',
        ),
      StylusLimitation.noPencilDoubleTapOrSqueeze => _t(
          'Apple Pencil double-tap and squeeze require UIPencilInteraction via a native iOS bridge.',
          'يتطلب النقر المزدوج وضغط Apple Pencil جسراً أصلياً لنظام iOS عبر UIPencilInteraction.',
        ),
      StylusLimitation.pressureDependsOnHardwareAndOs => _t(
          'Pressure is recorded only when the active stylus and OS expose a real range; otherwise stored as null.',
          'يُسجّل الضغط فقط عندما يوفّر القلم والنظام نطاقاً حقيقياً؛ وإلا يُحفظ كقيمة فارغة.',
        ),
      StylusLimitation.tiltDependsOnHardwareAndOs => _t(
          'Tilt and orientation are not guaranteed via raw Flutter Listener events and remain null.',
          'الميل والاتجاه غير مضمونين عبر أحداث Flutter Listener الخام ويظلّان فارغين.',
        ),
      StylusLimitation.penButtonsDependOnHardwareAndOs => _t(
          'Stylus side buttons work only if the device and OS forward them; unsupported actions fall back to toolbar tools.',
          'تعمل أزرار القلم فقط إذا مرّرها الجهاز والنظام؛ والإجراءات غير المدعومة تعود إلى شريط الأدوات.',
        ),
    };
  }

  String sampleDeviceLabel(InputSourceKind kind) {
    return switch (kind) {
      InputSourceKind.stylus => _t('Stylus', 'قلم'),
      InputSourceKind.invertedStylus => _t('Inverted stylus', 'قلم مقلوب'),
      InputSourceKind.touch => _t('Touch', 'لمس'),
      InputSourceKind.mouse => _t('Mouse', 'فأرة'),
      InputSourceKind.unknown => _t('Unknown', 'غير معروف'),
    };
  }

  String sampleCoordsLabel(double x, double y) =>
      _t('Position: (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})',
          'الموقع: (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})');

  String samplePressureLabel(double? pressure) => pressure == null
      ? _t('Pressure: Unavailable', 'الضغط: غير متاح')
      : _t('Pressure: ${pressure.toStringAsFixed(3)}',
          'الضغط: ${pressure.toStringAsFixed(3)}');

  String sampleButtonsLabel(Set<StylusButton> buttons) {
    if (buttons.isEmpty) {
      return _t('Buttons: None reported', 'الأزرار: لا يوجد');
    }
    final names = buttons.map((b) => b.name).join(', ');
    return _t('Buttons: $names', 'الأزرار: $names');
  }
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return locale.languageCode == 'en' || locale.languageCode == 'ar';
  }

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(AppLocalizations(locale));
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
