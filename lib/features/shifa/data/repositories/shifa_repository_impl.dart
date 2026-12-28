import '../../domain/entities/shifa_entity.dart';
import '../../domain/repositories/shifa_repository.dart';
import '../models/shifa_constants.dart';
import '../../../../core/utils/search_text.dart';

class ShifaRepositoryImpl implements ShifaRepository {
  @override
  List<ShifaCategory> getCategories() {
    return ShifaConstants.categories;
  }

  @override
  List<ShifaEntity> getAllDuas() {
    return ShifaConstants.allDuas;
  }

  @override
  List<ShifaEntity> getDuasByCategory(String categoryId) {
    return ShifaConstants.categories
        .firstWhere((cat) => cat.id == categoryId,
            orElse: () => ShifaCategory(id: '', titleEn: '', titleUr: '', titlePs: '', duas: []))
        .duas;
  }

  @override
  List<ShifaEntity> searchDuas(String query) {
    if (query.trim().isEmpty) return ShifaConstants.allDuas;
    return ShifaConstants.allDuas.where((dua) => SearchText.matches(query, [
      dua.titleEn,
      dua.titleUr,
      dua.titlePs,
      dua.arabic,
      dua.translationEn,
      dua.translationUr,
      dua.translationPs,
      dua.instructionEn,
      dua.instructionUr,
      dua.instructionPs,
      dua.reference,
    ])).toList();
  }
}
