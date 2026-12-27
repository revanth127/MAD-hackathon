/// Single source of truth for issue categories (AGENTS.md "Categories").
library;

/// A civic issue category.
class CivicCategory {
  const CivicCategory(this.id, this.label);

  /// Stable machine identifier (used by backend RPCs and map filters).
  final String id;

  /// Human readable label shown in the UI.
  final String label;
}

/// All categories in display order.
const List<CivicCategory> kCategories = [
  CivicCategory('pothole', 'Pothole'),
  CivicCategory('damaged_road', 'Damaged road'),
  CivicCategory('drainage_sewage', 'Drainage / sewage'),
  CivicCategory('stagnant_water', 'Stagnant water'),
  CivicCategory('garbage_mosquito', 'Garbage / mosquito'),
  CivicCategory('streetlight', 'Streetlight'),
  CivicCategory('bus_crowding', 'Bus crowding'),
];
