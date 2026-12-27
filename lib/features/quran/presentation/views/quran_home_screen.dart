import 'package:mubin/core/app_colors.dart';
import 'package:mubin/core/services/ad_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_islamic_icons/flutter_islamic_icons.dart';
import 'package:mubin/core/services/settings_controller.dart';
import 'package:mubin/features/quran/presentation/controllers/quran_progress_controller.dart';
import 'package:mubin/features/quran/presentation/widgets/khatam_progress_card.dart';
import 'package:mubin/features/quran/presentation/views/mushaf_view_screen.dart';
import 'package:mubin/features/quran/presentation/views/surah_list_screen.dart';
import 'package:mubin/features/quran/presentation/views/juz_list_screen.dart';
import 'package:mubin/features/quran/presentation/views/bookmark_list_screen.dart';
import 'package:mubin/features/quran/presentation/views/quran_audio_player_screen.dart';
import '../../../../core/widgets/ad_banner_widget.dart';

class QuranHomeScreen extends ConsumerWidget {
  const QuranHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progressState = ref.watch(quranProgressControllerProvider);
    final settings = ref.watch(settingsControllerProvider);
    final isUrdu = settings.language == 'ur';
    final isPashto = settings.language == 'ps';
    final isRtl = isUrdu || isPashto;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark
          ? AppColors.backgroundDark
          : AppColors.backgroundLight,
      appBar: AppBar(
        title: Text(
          isUrdu ? 'القرآن الکریم' : (isPashto ? 'القرآن الكريم' : 'Al-Quran'),
          style: TextStyle(
            fontFamily: isPashto ? 'Amiri' : (isUrdu ? 'NotoNastaliqUrdu' : 'Poppins'),
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
            fontSize: isRtl ? 18 : 20,
            color: isDark
                ? AppColors.textPrimaryDark
                : AppColors.textPrimaryLight,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new,
            size: 20,
            color: isDark
                ? AppColors.textPrimaryDark
                : AppColors.textPrimaryLight,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.primaryTeal,
        backgroundColor: isDark
            ? AppColors.surfaceDark
            : AppColors.surfaceLight,
        onRefresh: () async {
          await ref
              .read(quranProgressControllerProvider.notifier)
              .loadProgress();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            crossAxisAlignment: isRtl
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),

              // Khatam Progress Section
              progressState.when(
                data: (progress) => KhatamProgressCard(
                  lastReadPage: progress.lastReadPage,
                  isUrdu: isUrdu,
                  isPashto: isPashto,
                  onTap: () {
                    AdHelper.maybeShowActionInterstitial(
                      context,
                      actionKey: 'quran_completion',
                      every: 0,
                      onContinue: () {
                        if (!context.mounted) return;
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => MushafViewScreen(
                              initialPage: progress.lastReadPage,
                              highlightVerseId: progress.lastReadVerseId,
                              isBookmarkHighlight: false,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
                loading: () => const _LoadingPlaceholder(),
                error: (err, stack) => _ErrorPlaceholder(
                  error: err.toString(),
                  onRetry: () => ref
                      .read(quranProgressControllerProvider.notifier)
                      .loadProgress(),
                ),
              ),

              const SizedBox(height: 30),

              // Grid Menu
              LayoutBuilder(
                builder: (context, constraints) {
                  final crossAxisCount = constraints.maxWidth > 600 ? 4 : 2;
                  return GridView.count(
                    crossAxisCount: crossAxisCount,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: constraints.maxWidth > 600 ? 1.0 : 1.35,
                    children: [
                      _buildMinimalMenu(
                        context,
                        title: isUrdu ? 'سورتیں' : (isPashto ? 'سورتونه' : 'Surah'),
                        icon: FlutterIslamicIcons.solidQuran,
                        baseColor: AppColors.lightTeal,
                        isPashto: isPashto,
                        isUrdu: isUrdu,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const SurahListScreen(),
                          ),
                        ),
                      ),
                      _buildMinimalMenu(
                        context,
                        title: isUrdu ? 'پارے' : (isPashto ? 'پارې' : 'Juz'),
                        icon: FlutterIslamicIcons.solidQuran2,
                        baseColor: AppColors.lightTeal,
                        isPashto: isPashto,
                        isUrdu: isUrdu,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const JuzListScreen(),
                          ),
                        ),
                      ),
                      _buildMinimalMenu(
                        context,
                        title: isUrdu ? 'بک مارک' : (isPashto ? 'نښانې' : 'Bookmarks'),
                        icon: Icons.bookmark_rounded,
                        baseColor: AppColors.lightTeal,
                        isPashto: isPashto,
                        isUrdu: isUrdu,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const BookmarkListScreen(),
                          ),
                        ),
                      ),
                      _buildMinimalMenu(
                        context,
                        title: isUrdu ? 'تلاوت آڈیو' : (isPashto ? 'تلاوت آډیو' : 'Audio'),
                        icon: Icons.audiotrack_rounded,
                        baseColor: AppColors.lightTeal,
                        isPashto: isPashto,
                        isUrdu: isUrdu,
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) =>
                                const QuranAudioPlayerScreen(),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              const AdBannerWidget(),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMinimalMenu(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color baseColor,
    required VoidCallback onTap,
    bool isPashto = false,
    bool isUrdu = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: isDark
              ? baseColor.withValues(alpha: 0.12)
              : baseColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? baseColor.withValues(alpha: 0.3)
                : baseColor.withValues(alpha: 0.2),
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: isDark ? baseColor.withValues(alpha: 0.9) : baseColor,
              size: 32,
            ),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontFamily: isPashto ? 'Amiri' : (isUrdu ? 'NotoNastaliqUrdu' : 'Poppins'),
                fontWeight: FontWeight.bold,
                fontSize: isPashto || isUrdu ? 14 : 16,
                letterSpacing: 0.3,
                color: isDark
                    ? AppColors.textPrimaryDark
                    : AppColors.textPrimaryLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingPlaceholder extends StatelessWidget {
  const _LoadingPlaceholder();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      height: 140,
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
          width: 1,
        ),
      ),
      child: const Center(
        child: CircularProgressIndicator(color: AppColors.primaryTeal),
      ),
    );
  }
}

class _ErrorPlaceholder extends StatelessWidget {
  final String error;
  final VoidCallback? onRetry;

  const _ErrorPlaceholder({required this.error, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      height: 140,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.surfaceDark : AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.borderDark : AppColors.borderLight,
          width: 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: AppColors.error.withValues(alpha: 0.8),
            size: 24,
          ),
          const SizedBox(height: 8),
          Text(
            'Failed to load progress',
            style: TextStyle(
              color: isDark
                  ? AppColors.textPrimaryDark
                  : AppColors.textPrimaryLight,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Retry'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primaryTeal,
              ),
            ),
        ],
      ),
    );
  }
}
