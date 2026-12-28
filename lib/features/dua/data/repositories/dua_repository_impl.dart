import '../../domain/entities/dua_entity.dart';
import '../../domain/repositories/dua_repository.dart';
import '../models/dua_constants.dart';
import '../../../../core/utils/search_text.dart';

class DuaRepositoryImpl implements DuaRepository {
  @override
  List<DuaCategory> getCategories() {
    return DuaConstants.categories;
  }

  @override
  List<DuaEntity> getAllDuas() {
    return DuaConstants.allDuas;
  }

  @override
  List<DuaEntity> searchDuas(String query) {
    if (query.trim().isEmpty) return DuaConstants.allDuas;
    return DuaConstants.allDuas.where((dua) => SearchText.matches(query, [
      dua.titleEn,
      dua.titleUr,
      dua.titlePs,
      dua.arabic,
      dua.translationEn,
      dua.translationUr,
      dua.translationPs,
      dua.reference,
    ])).toList();
  }
}
