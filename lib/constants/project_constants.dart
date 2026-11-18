/// Single source of truth for the collection UI + owner form.
/// Extend this list only here.
const projectCategories = [
  'Template',
  'Web Project',
  'Android App',
];

/// The default category for new projects in the owner upload form.
const defaultProjectCategory = 'Web Project';

/// Legacy values that used to live in [projectCategories] or older builds.
const legacyProjectCategories = [
  'Web App (Dart)',
  'Mobile App',
  'Python',
  'Java',
  'PHP',
  'Other',
];

/// Every category value the app still understands when reading Firestore
/// documents (current + legacy).
const allKnownProjectCategories = [
  ...projectCategories,
  ...legacyProjectCategories,
];

/// Mapping from primary category chip key to every stored Firestore category
/// value that chip should match.
const categoryFilterGroups = {
  'Template': ['Template'],
  'Web Project': ['Web Project', 'Web App (Dart)', 'PHP'],
  'Android App': ['Android App', 'Mobile App'],
};

/// The student-facing NAME for a stored category value.
String projectCategoryLabel(String stored) => switch (stored) {
  'Template' => 'Template',
  'Web Project' || 'Web App (Dart)' || 'PHP' => 'Web App',
  'Android App' || 'Mobile App' => 'Android App',
  _ => stored,
};

/// Helper description text for Template projects.
const kTemplateCategoryHelper =
    'Frontend only - UI design and pages, no backend or database.';

/// NOTE (Step 9): 'School Project' is left in place ON PURPOSE.
const projectTypes = [
  'School Project',
  'College Project',
  'Mini Project',
  'Final Year Project',
];

const maxPreviewImages = 8;
const maxMainFeatures = 20;
const maxShortDescriptionChars = 160;

const pricePresets = [
  (label: 'Under ₹200', min: 0.0, max: 200.0),
  (label: '₹200 - ₹500', min: 200.0, max: 500.0),
  (label: 'Above ₹500', min: 500.0, max: 999999.0),
];

/// Owner (admin) emails. Used by the UI to show/hide owner-only buttons/menu.
/// Real enforcement is the Firestore rules and the OWNER_EMAILS secret —
/// all three places MUST list the same addresses.
///
/// Lower-case only: comparisons trim + lower-case both sides.
const ownerEmails = [
  'garavindh249@gmail.com',
  'testing1213@gmail.com',
];
