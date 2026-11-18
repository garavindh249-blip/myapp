import 'package:flutter/material.dart';

import '../../models/project.dart';

/// A soft gradient per category, used for the shimmer placeholder when a
/// project has no thumbnail yet.
class CategoryGradient {
  final List<Color> colors;

  const CategoryGradient(this.colors);

  static const CategoryGradient _default = CategoryGradient([
    Color(0xFF4F46E5),
    Color(0xFF7C3AED),
    Color(0xFFA855F7),
  ]);

  static const Map<String, CategoryGradient> _cache = {
    // Current categories (see project_constants.dart).
    'Template': CategoryGradient([
      Color(0xFF0D9488),
      Color(0xFF115E59),
      Color(0xFF2DD4BF),
    ]),
    'Web Project': CategoryGradient([
      Color(0xFF0F766E),
      Color(0xFF134E4A),
      Color(0xFF2DD4BF),
    ]),
    'Web App (Dart)': CategoryGradient([
      Color(0xFF0284C7),
      Color(0xFF075985),
      Color(0xFF38BDF8),
    ]),
    'Android App': CategoryGradient([
      Color(0xFF6D28D9),
      Color(0xFF4C1D95),
      Color(0xFFA78BFA),
    ]),
    // Legacy values kept so older Firestore documents keep their shimmer colour.
    'Mobile App': CategoryGradient([
      Color(0xFF6D28D9),
      Color(0xFF4C1D95),
      Color(0xFFA78BFA),
    ]),
    'Python': CategoryGradient([
      Color(0xFFB45309),
      Color(0xFF854D0E),
      Color(0xFFF59E0B),
    ]),
    'Java': CategoryGradient([
      Color(0xFFB91C1C),
      Color(0xFF7F1D1D),
      Color(0xFFFF6B6B),
    ]),
    'PHP': CategoryGradient([
      Color(0xFF9A3412),
      Color(0xFF831A1A),
      Color(0xFFFF922B),
    ]),
    'Other': CategoryGradient([
      Color(0xFF4F46E5),
      Color(0xFF7C3AED),
      Color(0xFFA855F7),
    ]),
  };

  static CategoryGradient forCategory(String category) {
    return _cache[category] ?? _default;
  }

  static List<Color> toList(CategoryGradient g) => g.colors;

  @visibleForTesting
  static void clearCache() {
    _cache.clear();
  }
}

extension CategoryGradientExtension on Project {
  CategoryGradient get categoryGradient =>
      CategoryGradient.forCategory(category);
}
