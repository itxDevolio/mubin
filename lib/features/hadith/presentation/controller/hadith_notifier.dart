import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/entities/hadith.dart';
import '../../domain/repositories/hadith_repository.dart';
import '../../data/repositories/hadith_repository_impl.dart';
import '../../data/datasources/hadith_local_data_source.dart';
import '../../../../core/services/settings_controller.dart';

// 1. Define State Classes
sealed class HadithState {}
class HadithInitial extends HadithState {}
class HadithLoading extends HadithState {}
class HadithLoaded extends HadithState {
  final List<HadithEntity> hadiths;
  HadithLoaded(this.hadiths);
}
class HadithError extends HadithState {
  final String message;
  HadithError(this.message);
}

// 2. Define Notifier Class
class HadithNotifier extends Notifier<HadithState> {
  @override
  HadithState build() => HadithInitial();

  Future<void> fetchHadiths(String bookSlug, String chapterNumber) async {
    state = HadithLoading();
    try {
      final repository = ref.read(hadithRepositoryProvider);
      final data = await repository.getHadiths(bookSlug, chapterNumber);
      state = HadithLoaded(data);
    } catch (e) {
      state = HadithError(e.toString());
    }
  }
}

// 3. Providers
final hadithRepositoryProvider = Provider<HadithRepository>((ref) {
  return HadithRepositoryImpl(HadithLocalDataSource());
});

final hadithProvider = NotifierProvider<HadithNotifier, HadithState>(() {
  return HadithNotifier();
});

class HadithLanguageNotifier extends Notifier<String> {
  @override
  String build() {
    final settings = ref.watch(settingsControllerProvider);
    if (settings.language == 'en') {
      return 'en';
    } else if (settings.language == 'ur') {
      return 'ur';
    } else if (settings.language == 'ps') {
      // In Pashto mode, default to Urdu ('ur'), unless explicitly set to 'en'
      if (state == 'en') return 'en';
      return 'ur';
    } else {
      return 'ur';
    }
  }

  void setHadithLanguage(String lang) {
    state = lang;
  }
}

final hadithLanguageProvider = NotifierProvider<HadithLanguageNotifier, String>(() {
  return HadithLanguageNotifier();
});
