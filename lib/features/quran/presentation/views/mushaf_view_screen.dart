import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mubin/core/app_colors.dart';
import 'package:quran/quran.dart' as quran;
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../../../core/services/settings_controller.dart';
import '../../../../core/utils/quran_utils.dart';
import '../controllers/quran_progress_controller.dart';
import '../../../../services/translation_service.dart';
import '../../../../services/quran_db_service.dart';
import '../../../../services/quran_metadata_service.dart';
import '../../domain/entities/verse.dart';
import '../widgets/verse_bottom_sheet.dart';
import '../controllers/quran_audio_player_controller.dart';

class MushafViewScreen extends ConsumerStatefulWidget {
  final int? initialPage;
  final int? surahNumber;
  final int? verseNumber;
  final bool shouldUpdateProgress;
  final int? highlightVerseId;
  final bool isBookmarkHighlight;

  const MushafViewScreen({
    super.key,
    this.initialPage,
    this.surahNumber,
    this.verseNumber,
    this.shouldUpdateProgress = true,
    this.highlightVerseId,
    this.isBookmarkHighlight = false,
  });

  @override
  ConsumerState<MushafViewScreen> createState() => _MushafViewScreenState();
}

class _MushafViewScreenState extends ConsumerState<MushafViewScreen> {
  late PageController _pageController;
  late int _currentPage;
  static const int _totalPages = 548; // Total pages in the bundled IndoPak Mushaf database
  static const int _khatamDuaIndex = _totalPages;
  static const int _wrapPageIndex = _totalPages + 1;
  static const Map<int, int> _juzStartPageOverrides = {
    4: 56,
    7: 110,
    11: 182,
    14: 236,
    20: 344,
    21: 362,
    23: 398,
  };
  static final Map<String, int> _juzStartVerseToNumber =
      _buildJuzStartVerseMap();

  static Map<String, int> _buildJuzStartVerseMap() {
    final startsByVerse = <String, int>{};
    for (var juz = 1; juz <= 30; juz++) {
      final firstEntry = quran.getSurahAndVersesFromJuz(juz).entries.first;
      startsByVerse['${firstEntry.key}:${firstEntry.value.first}'] = juz;
    }
    return startsByVerse;
  }

  int? _selectedSurah;
  int? _selectedAyah;
  bool _isLoadingPage = false;
  String? _initialPageError;

  final Map<int, List<QuranLine>> _pageLinesCache = {};
  final Map<int, Object> _pageLoadErrors = {};
  final Set<int> _loadingPages = {};
  final Map<String, TapGestureRecognizer> _wordTapRecognizers = {};
  final Map<String, Timer> _wordLongPressTimers = {};

  Future<void> _loadPage(int pageNumber) async {
    if (_pageLinesCache.containsKey(pageNumber) ||
        !_loadingPages.add(pageNumber)) {
      return;
    }
    try {
      final lines = await QuranDbService().getPageLines(pageNumber);
      if (!mounted) return;
      _pageLinesCache[pageNumber] = lines;
      _pageLoadErrors.remove(pageNumber);
      if (pageNumber == _currentPage) setState(() {});
    } catch (error, stackTrace) {
      debugPrint('Failed to load Mushaf page $pageNumber: $error\n$stackTrace');
      if (mounted) {
        setState(() => _pageLoadErrors[pageNumber] = error);
      }
    } finally {
      _loadingPages.remove(pageNumber);
    }
  }

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    if (widget.initialPage != null) {
      _currentPage = widget.initialPage!.clamp(1, _totalPages);
      _pageController = PageController(initialPage: _currentPage - 1);
      _loadPage(_currentPage);
      _prefetchAdjacentPages(_currentPage);
      _initScreen();
    } else {
      _currentPage = 1;
      _pageController = PageController(initialPage: 0);
      _isLoadingPage = true;
      _resolveInitialPage();
    }
  }

  Future<void> _resolveInitialPage() async {
    try {
      var page = 1;
      if (widget.highlightVerseId != null) {
        final surah = widget.highlightVerseId! ~/ 1000;
        final ayah = widget.highlightVerseId! % 1000;
        page = await QuranDbService().getPageForVerse(surah, ayah);
      } else if (widget.surahNumber != null) {
        page = await QuranDbService().getStartingPageForSurah(widget.surahNumber!);
      }

      if (!mounted) return;
      setState(() {
        _currentPage = page.clamp(1, _totalPages);
        _pageController.jumpToPage(_currentPage - 1);
        _isLoadingPage = false;
        _initialPageError = null;
      });
      _loadPage(_currentPage);
      _prefetchAdjacentPages(_currentPage);
      _initScreen();
    } catch (error, stackTrace) {
      debugPrint('Failed to resolve initial Mushaf page: $error\n$stackTrace');
      if (mounted) {
        setState(() {
          _isLoadingPage = false;
          _initialPageError = error.toString();
        });
      }
    }
  }

  void _prefetchAdjacentPages(int pageNum) {
    for (int p = pageNum - 1; p <= pageNum + 1; p++) {
      if (p >= 1 && p <= _totalPages && !_pageLinesCache.containsKey(p)) {
        _loadPage(p);
      }
    }
  }

  Future<void> _initScreen() async {
    if (widget.shouldUpdateProgress) {
      ref
          .read(quranProgressControllerProvider.notifier)
          .updateProgress(_currentPage);
    }

  }

  @override
  void dispose() {
    WakelockPlus.disable();
    _pageController.dispose();
    for (final timer in _wordLongPressTimers.values) {
      timer.cancel();
    }
    for (final recognizer in _wordTapRecognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  String _shapeLamAlefLigatures(String text) {
    if (text.isEmpty) return text;

    final lamAlef = RegExp(
      r'\u0644([\u0610-\u061A\u064B-\u065F\u0670]*)([\u0627\u0622\u0623\u0625])',
    );
    const nonConnectingPreviousLetters =
        '\u0621\u0622\u0623\u0625\u0627\u0629\u062f\u0630\u0631\u0632\u0648\u0649\u0671\u0624';

    return text.replaceAllMapped(lamAlef, (match) {
      final marks = match.group(1) ?? '';
      final alef = match.group(2)!;
      final beforeLam = match.start == 0 ? '' : text.substring(0, match.start);
      final previousBase = beforeLam.replaceAll(
        RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670]+$'),
        '',
      );
      final previousRune = previousBase.isEmpty
          ? null
          : previousBase.runes.last;
      final connectsFromPrevious = previousRune != null &&
          !nonConnectingPreviousLetters.contains(String.fromCharCode(previousRune));

      final forms = switch (alef) {
        '\u0622' => connectsFromPrevious ? '\uFEF6' : '\uFEF5',
        '\u0623' => connectsFromPrevious ? '\uFEF8' : '\uFEF7',
        '\u0625' => connectsFromPrevious ? '\uFEFA' : '\uFEF9',
        _ => connectsFromPrevious ? '\uFEFC' : '\uFEFB',
      };

      // This changes only the displayed glyph form; the stored Quran text/order stays intact.
      return '$forms$marks';
    });
  }

  TextSpan _buildWordSpan(
    String rawText,
    TextStyle style,
    String key,
    VoidCallback onTap,
    VoidCallback onLongPress,
  ) {
    final recognizer = _wordTapRecognizers.putIfAbsent(
      key,
      () => TapGestureRecognizer(),
    )
      ..onTapDown = (_) {
        _wordLongPressTimers.remove(key)?.cancel();
        _wordLongPressTimers[key] = Timer(
          const Duration(milliseconds: 500),
          onLongPress,
        );
      }
      ..onTapCancel = () {
        _wordLongPressTimers.remove(key)?.cancel();
      }
      ..onTap = () {
        final longPressTimer = _wordLongPressTimers.remove(key);
        if (longPressTimer?.isActive ?? false) {
          longPressTimer!.cancel();
          onTap();
        }
      };
    return TextSpan(
      text: '${_shapeLamAlefLigatures(rawText)}\u200A',
      style: style,
      recognizer: recognizer,
    );
  }

  Future<void> _onWordLongPressed(int surah,
      int ayah,
      Map<String, dynamic> word,) async {
    final verseId = surah * 1000 + ayah;
    setState(() {
      _selectedSurah = surah;
      _selectedAyah = ayah;
    });
    await ref
        .read(quranProgressControllerProvider.notifier)
        .updateProgress(_currentPage, verseId: verseId);
  }

  Future<void> _onWordTapped(int surah,
      int ayah,
      Map<String, dynamic> word,) async {
    setState(() {
      _selectedSurah = surah;
      _selectedAyah = ayah;
    });

    final settings = ref.read(settingsControllerProvider);
    final currentLang = settings.language;
    final isUrdu = currentLang == 'ur';
    final isPashto = currentLang == 'ps';

    final verseArabicText = await QuranDbService().getVerseText(surah, ayah);
    final translation = await TranslationService().getTranslation(
      surah,
      ayah,
      language: currentLang,
    );
    final audioUrl = quran.getAudioURLByVerse(surah, ayah);
    final juzNum = quran.getJuzNumber(surah, ayah);

    final verse = Verse(
      id: surah * 1000 + ayah,
      surahNumber: surah,
      verseNumber: ayah,
      juzNumber: juzNum,
      pageNumber: _currentPage,
      textArabic: verseArabicText.isNotEmpty
          ? verseArabicText
          : (word['text']?.toString() ?? ''),
      translation:
      translation ??
          (isUrdu
              ? 'ترجمہ دستیاب نہیں'
              : (isPashto
              ? 'ترجمه و نه موندل شوه'
              : 'Translation not available')),
      audioUrl: audioUrl,
    );

    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme
          .of(context)
          .cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => VerseBottomSheet(verse: verse),
    );

    if (mounted) {
      setState(() {
        _selectedSurah = null;
        _selectedAyah = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final isUrdu = settings.language == 'ur';
    final isPashto = settings.language == 'ps';
    final isDark = Theme
        .of(context)
        .brightness == Brightness.dark;

    if (_isLoadingPage || _initialPageError != null) {
      return Scaffold(
        backgroundColor: isDark
            ? const Color(0xFF121212)
            : const Color(0xFFFAF6EE),
        body: Center(
          child: _isLoadingPage
              ? const CircularProgressIndicator(color: AppColors.primaryTeal)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Mushaf page load nahi ho saka.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _isLoadingPage = true;
                          _initialPageError = null;
                        });
                        _resolveInitialPage();
                      },
                      child: const Text('Dobara koshish karein'),
                    ),
                  ],
                ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF121212)
          : const Color(0xFFFAF6EE),
      appBar: AppBar(
        backgroundColor: isDark
            ? const Color(0xFF1E1E1E)
            : const Color(0xFFFAF6EE),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new,
            size: 20,
            color: isDark ? Colors.white : AppColors.primaryTeal,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          "القرآن المجید",
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: AppColors.primaryTeal,
          ),
        ),
      ),
      body: SafeArea(
        child: PageView.builder(
          controller: _pageController,
          itemCount: _totalPages + 2,
          reverse: true, // Always traditional Right-to-Left Mushaf reading direction regardless of language
          onPageChanged: (idx) {
            if (idx == _wrapPageIndex) {
              setState(() {
                _currentPage = 1;
                _selectedSurah = null;
                _selectedAyah = null;
              });
              _pageController.jumpToPage(0);
              _loadPage(1);
              _prefetchAdjacentPages(1);
              if (widget.shouldUpdateProgress) {
                ref.read(quranProgressControllerProvider.notifier).updateProgress(1);
              }
              return;
            }
            if (idx == _khatamDuaIndex) {
              setState(() {
                _selectedSurah = null;
                _selectedAyah = null;
              });
              return;
            }
            final newPage = idx + 1;
            setState(() {
              _currentPage = newPage;
              _selectedSurah = null;
              _selectedAyah = null;
            });
            _prefetchAdjacentPages(newPage);
            if (widget.shouldUpdateProgress) {
              ref
                  .read(quranProgressControllerProvider.notifier)
                  .updateProgress(newPage);
            }
          },
          itemBuilder: (context, index) {
            if (index == _khatamDuaIndex) {
              return _buildKhatamDuaPage(isDark, isUrdu, isPashto);
            }
            final pageNumber = index == _wrapPageIndex ? 1 : index + 1;
            final lines = _pageLinesCache[pageNumber];
            if (lines == null) {
              final loadError = _pageLoadErrors[pageNumber];
              if (loadError != null) {
                return Center(
                  child: TextButton.icon(
                    onPressed: () {
                      setState(() => _pageLoadErrors.remove(pageNumber));
                      _loadPage(pageNumber);
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Page load nahi hua — dobara try karein'),
                  ),
                );
              }
              _loadPage(pageNumber);
              return const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primaryTeal,
                  ),
                ),
              );
            }
            if (lines.isEmpty) {
              return const Center(child: Text('Page not found'));
            }

            final surahNameLine = lines.firstWhere(
                  (l) => l.lineType == 'surah_name',
              orElse: () =>
                  QuranLine(
                    pageNumber: pageNumber,
                    lineNumber: 0,
                    lineType: '',
                    isCentered: false,
                    text: '',
                    words: [],
                  ),
            );
            final bool hasNewSurah = surahNameLine.lineType == 'surah_name';
            final int? startingSurahNum = surahNameLine.surahNumber;

            final juzNum = QuranMetadataService().getJuzForIndoPakPage(
              pageNumber,
            );

            return Container(
              margin: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 2,
              ),
              padding: const EdgeInsets.all(4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Real Mushaf Top Header with reduced opacity and increased spacing
                  Opacity(
                    opacity: 0.6,
                    child: _buildRealMushafTopHeader(
                      pageNumber,
                      juzNum,
                      isDark,
                      hasNewSurah: hasNewSurah,
                      startingSurah: startingSurahNum,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Divider(
                    height: 2,
                    thickness: 0.6,
                    color: AppColors.primaryTeal,
                  ),
                  const SizedBox(height: 12),

                  // 2. Lines Body (Centered and compact for page 1 & 2, spaceBetween for others)
                  Expanded(
                    child: Column(
                      mainAxisAlignment:
                      (pageNumber == 1 || pageNumber == 2)
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: lines
                          .asMap()
                          .entries
                          .map((entry) {
                        final idx = entry.key;
                        final line = entry.value;
                        final prevLine = idx > 0 ? lines[idx - 1] : null;
                        final isBasmallahAfterSurahName =
                            line.lineType == 'basmallah' &&
                                prevLine?.lineType == 'surah_name';

                        if (isBasmallahAfterSurahName) {
                          return const SizedBox.shrink();
                        }

                        final firstAyahLine = lines.firstWhere(
                          (candidate) => candidate.lineType == 'ayah',
                          orElse: () => lines.first,
                        );
                        final isForcedJuzStartLine =
                            _juzStartPageOverrides.containsValue(pageNumber) &&
                                line.lineType == 'ayah' &&
                                line.lineNumber == firstAyahLine.lineNumber;
                        final isCanonicalJuzStartLine = line.words.any((word) {
                          final surah =
                              int.tryParse((word['surah'] ?? '').toString());
                          final ayah =
                              int.tryParse((word['ayah'] ?? '').toString());
                          if (surah == null || ayah == null) return false;

                          final juzNumber =
                              _juzStartVerseToNumber['$surah:$ayah'];
                          if (juzNumber == null ||
                              _juzStartPageOverrides.containsKey(juzNumber)) {
                            return false;
                          }

                          // Mark only the first physical line containing the
                          // exact opening verse of a juz.
                          return !(prevLine?.words.any((previousWord) {
                                final previousSurah = int.tryParse(
                                  (previousWord['surah'] ?? '').toString(),
                                );
                                final previousAyah = int.tryParse(
                                  (previousWord['ayah'] ?? '').toString(),
                                );
                                return previousSurah == surah &&
                                    previousAyah == ayah;
                              }) ??
                              false);
                        });
                        final isJuzStartLine =
                            isForcedJuzStartLine || isCanonicalJuzStartLine;
                        return Container(
                          padding: EdgeInsets.only(
                            top: (pageNumber == 1 || pageNumber == 2) ? 6.0 : 1.0,
                            bottom: (pageNumber == 1 || pageNumber == 2) ? 6.0 : 4.5,
                            left: 4.0,
                            right: 4.0,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.18)
                                    : Colors.black.withValues(alpha: 0.15),
                                width: 0.8,
                              ),
                            ),
                          ),
                          child: _buildLineWidget(
                            line,
                            isDark,
                            pageNumber,
                            isJuzStartLine: isJuzStartLine,
                          ),
                        );
                      }).toList(),
                    ),
                  ),

                  // 3. Real Mushaf Bottom Footer (Removed)
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _restartKhatam() async {
    setState(() {
      _currentPage = 1;
      _selectedSurah = null;
      _selectedAyah = null;
    });
    _pageController.jumpToPage(0);
    _loadPage(1);
    _prefetchAdjacentPages(1);
    if (widget.shouldUpdateProgress) {
      await ref.read(quranProgressControllerProvider.notifier).updateProgress(1);
    }
  }

  Widget _buildKhatamDuaPage(bool isDark, bool isUrdu, bool isPashto) {
    final textColor = isDark ? Colors.white : const Color(0xFF24332F);
    final surfaceColor = isDark ? const Color(0xFF1B2925) : Colors.white;
    final fontFamily = isUrdu ? 'NotoNastaliqUrdu' : (isPashto ? 'Amiri' : 'Poppins');
    final textDirection = isUrdu || isPashto ? TextDirection.rtl : TextDirection.ltr;
    final alignment = isUrdu || isPashto ? TextAlign.right : TextAlign.left;

    final title = isUrdu
        ? 'قرآنِ کریم مکمل کرنے پر مبارک باد'
        : (isPashto ? 'د قرآن کریم د ختم مبارکي' : 'Congratulations on Completing the Quran');
    const brandLine = 'MUBIN';
    final brandCredit = isUrdu
        ? 'کی جانب سے'
        : (isPashto ? 'له لوري' : 'From the Mubin team');
    final personalDua = isUrdu
        ? 'سب سے پہلے اپنے لیے دل سے دعا کیجیے کہ اللہ تعالیٰ آپ کی تلاوت قبول فرمائے، آپ کی مغفرت کرے اور دنیا و آخرت میں بھلائی عطا فرمائے۔'
        : (isPashto
            ? 'تر هر څه مخکې د ځان لپاره په اخلاص دعا وکړئ: الله دې ستاسو تلاوت قبول کړي، تاسو وبښي او په دنیا او آخرت کې خیر درکړي.'
            : 'First, make a heartfelt dua for yourself. May Allah accept your recitation, forgive you, and grant you goodness in this life and the Hereafter.');
    final familyDua = isUrdu
        ? 'اپنے والدین، گھر والوں اور عزیز دوستوں کو بھی خلوص کے ساتھ دعاؤں میں یاد رکھیے۔ اللہ تعالیٰ سب کو صحت، عافیت، ہدایت اور اپنی رحمت عطا فرمائے۔'
        : (isPashto
            ? 'مور او پلار، د کورنۍ غړي او ګران ملګري هم په خپلو دعاوو کې یاد کړئ. الله دې ټولو ته روغتیا، عافیت، هدایت او خپل رحمت ورکړي.'
            : 'Remember your parents, family, and dear friends in your duas too. May Allah bless them with health, well-being, guidance, and His mercy.');
    final developersDua = isUrdu
        ? 'مبین کے ڈویلپرز کو بھی تہِ دل سے دعا میں یاد فرمائیے۔ اللہ تعالیٰ ان کی محنت اور اس ایپ کو قبول فرمائے، انہیں عذاب سے محفوظ رکھے اور اس ایپ کو ان کے لیے جنت الفردوس کا ذریعہ بنائے۔ آمین۔'
        : (isPashto
            ? 'د مبین جوړوونکي هم په مینه او اخلاص دعا کې یاد کړئ. الله دې د دوی هڅه او دا اپ قبول کړي، له عذابه دې وساتي او د جنت الفردوس وسیله دې ورته وګرځوي. آمین.'
            : 'Please remember Mubin’s developers sincerely in your duas. May Allah accept their work and this app, protect them from punishment, and make it a means for them to attain Jannatul Firdaus. Ameen.');
    final worldDua = isUrdu
        ? 'آخر میں پوری امت اور دنیا بھر کے لوگوں کے لیے دعا کیجیے۔ اللہ تعالیٰ سب کو امن، ہدایت اور آسانی عطا فرمائے، مصیبت زدہ لوگوں کی مدد فرمائے اور ہم سب کو جہنم سے نجات دے کر جنت الفردوس نصیب فرمائے۔ آمین۔'
        : (isPashto
            ? 'د ټول امت او د نړۍ د خلکو لپاره هم دعا وکړئ. الله دې ټولو ته امن او اساني ورکړي، د ستونزو او جګړو ځپلو خلکو مرسته دې وکړي، او موږ ټولو ته دې له دوزخه نجات او جنت الفردوس راکړي. آمین.'
            : 'Finally, pray for the Ummah and people everywhere. May Allah bring peace, guidance, and ease, help those facing hardship, and save us all from the Fire and grant us Jannatul Firdaus. Ameen.');
    final restartLabel = isUrdu ? 'دوبارہ شروع کریں' : (isPashto ? 'بیا پیل کړئ' : 'Start again');

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 34, 24, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                brandLine,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.primaryTeal,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.2,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                brandCredit,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.primaryTeal.withValues(alpha: 0.82),
                  fontSize: isUrdu ? 13 : 12,
                  fontWeight: FontWeight.w500,
                  fontFamily: fontFamily,
                  height: isUrdu ? 1.8 : 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor,
                  fontSize: isUrdu ? 20 : 22,
                  fontWeight: FontWeight.bold,
                  fontFamily: fontFamily,
                  height: isUrdu ? 1.9 : 1.4,
                ),
              ),
              const SizedBox(height: 28),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.primaryTeal.withValues(alpha: isDark ? 0.28 : 0.14),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.045),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      personalDua,
                      textAlign: alignment,
                      textDirection: textDirection,
                      style: TextStyle(
                        color: textColor,
                        fontSize: isUrdu ? 14 : 15,
                        fontWeight: FontWeight.w500,
                        fontFamily: fontFamily,
                        height: isUrdu ? 2.0 : 1.8,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      familyDua,
                      textAlign: alignment,
                      textDirection: textDirection,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.84),
                        fontSize: isUrdu ? 14 : 15,
                        fontFamily: fontFamily,
                        height: isUrdu ? 2.0 : 1.8,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      developersDua,
                      textAlign: alignment,
                      textDirection: textDirection,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.84),
                        fontSize: isUrdu ? 14 : 15,
                        fontFamily: fontFamily,
                        height: isUrdu ? 2.0 : 1.8,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      worldDua,
                      textAlign: alignment,
                      textDirection: textDirection,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.84),
                        fontSize: isUrdu ? 14 : 15,
                        fontFamily: fontFamily,
                        height: isUrdu ? 2.0 : 1.8,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Center(
                child: FilledButton(
                  onPressed: _restartKhatam,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primaryTeal,
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    restartLabel,
                    style: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRealMushafTopHeader(int pageNumber,
      int juzNum,
      bool isDark, {
        bool hasNewSurah = false,
        int? startingSurah,
      }) {
    String surahTitle = '';
    try {
      final pageData = quran.getPageData(pageNumber);
      if (pageData.isNotEmpty) {
        final sNum = startingSurah ?? (pageData.first['surah'] as int);
        surahTitle = quran.getSurahNameArabic(sNum);
      }
    } catch (_) {}

    final juzName = (juzNum >= 1 && juzNum <= 30)
        ? QuranUtils.juzNamesArabic[juzNum - 1]
        : 'الجزء $juzNum';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Left: Juz Name (not number)
        Text(
          juzName,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white60 : Colors.black54,
          ),
          textDirection: TextDirection.rtl,
        ),
        // Center: Clean smaller page number without background box
        Text(
          '$pageNumber',
          style: TextStyle(
            fontFamily: 'Poppins',
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white70 : AppColors.primaryTeal,
          ),
        ),
        // Right: Surah Name in Arabic (only name, no ayat or maki/madani)
        Text(
          surahTitle,
          style: TextStyle(
            fontFamily: 'Amiri',
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white70 : Colors.black87,
          ),
          textDirection: TextDirection.rtl,
        ),
      ],
    );
  }

  Widget _buildLineWidget(
    QuranLine line,
    bool isDark,
    int pageNumber, {
    bool isJuzStartLine = false,
  }) {
    final bool isPage1Or2 = pageNumber == 1 || pageNumber == 2;
    final double textFontSize = isPage1Or2 ? 26.0 : 28.0;

    if (line.lineType == 'surah_name') {
      int sNum = line.surahNumber ?? 0;
      if (sNum <= 0) {
        try {
          final pageData = quran.getPageData(pageNumber);
          if (pageData.isNotEmpty) {
            sNum = pageData.first['surah'] as int;
          }
        } catch (_) {}
      }
      if (sNum <= 0) sNum = 1;

      final surahName = quran.getSurahNameArabic(sNum);
      final verseCount = quran.getVerseCount(sNum);
      final rawRevelation = quran.getPlaceOfRevelation(sNum);
      final revelationPlace = rawRevelation == 'Makkah' ? 'مَكِّيَّةٌ' : 'مَدَنِيَّةٌ';

      final bool showBismillah = sNum != 9;

      final Color primaryColor =
      isDark ? const Color(0xFFE6C98A) : const Color(0xFF155B3B);

      final Color secondaryColor =
      isDark ? const Color(0xFFB9AA8C) : const Color(0xFF777064);

      // Helper for Arabic-Indic digits with i'rab
      String toArabicDigits(int number) {
        const english = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
        const arabic = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
        String val = number.toString();
        for (int i = 0; i < 10; i++) {
          val = val.replaceAll(english[i], arabic[i]);
        }
        return val;
      }

      final arabicVerseCount = '${toArabicDigits(verseCount)} آيَاتٍ';

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF152A22) : const Color(0xFFF4EEDC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? const Color(0xFF325946) : const Color(0xFFD4C3A3),
              width: 1,
            ),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              textDirection: TextDirection.rtl,
              children: [
                // Right: Surah Name
                Text(
                  'سُورَةُ $surahName',
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: primaryColor,
                  ),
                ),

                // Center: Bismillah
                if (showBismillah)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِیْمِ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: primaryColor,
                        ),
                      ),
                    ),
                  ),

                // Left: Maki / Madani Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.3),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    revelationPlace,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: primaryColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (line.lineType == 'basmallah') {
      return Container(
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _shapeLamAlefLigatures(line.text),
            style: TextStyle(
              fontFamily: 'IndoPakFont',
              fontSize: textFontSize,
              height: 1.0,
              color: isDark ? AppColors.accentGold : AppColors.darkTeal,
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final textSpans = line.words.map((word) {
      final wordSurah =
          int.tryParse((word['surah'] ?? 1).toString()) ?? 1;
      final wordAyah =
          int.tryParse((word['ayah'] ?? 1).toString()) ?? 1;
      final wordVerseId = wordSurah * 1000 + wordAyah;

      final isSelected =
          _selectedSurah == wordSurah && _selectedAyah == wordAyah;
      final isHighlighted =
          widget.highlightVerseId != null &&
              widget.highlightVerseId == wordVerseId;

      Color textColor;
      if (isSelected ||
          (isHighlighted && !widget.isBookmarkHighlight)) {
        textColor = AppColors.accentGold;
      } else if (isHighlighted && widget.isBookmarkHighlight) {
        textColor = AppColors.primaryTeal;
      } else if (quran.isSajdahVerse(wordSurah, wordAyah)) {
        textColor = const Color(0xFFD32F2F);
      } else if (isJuzStartLine) {
        textColor = const Color(0xFF2E9B57);
      } else {
        textColor = isDark ? Colors.white : Colors.black87;
      }

      final wordStyle = TextStyle(
        fontFamily: 'IndoPakFont',
        fontSize: textFontSize,
        height: 1.02,
        color: textColor,
        backgroundColor: Colors.transparent,
      );

      final wordKey = '${word['id'] ?? '$wordSurah:$wordAyah:${word['text']}'}';
      return _buildWordSpan(
        word['text']?.toString() ?? '',
        wordStyle,
        wordKey,
        () => _onWordTapped(wordSurah, wordAyah, word),
        () => _onWordLongPressed(wordSurah, wordAyah, word),
      );
    }).toList();

    return Container(
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(children: textSpans),
          textAlign: TextAlign.center,
          textDirection: TextDirection.rtl,
        ),
      ),
    );
  }
}
