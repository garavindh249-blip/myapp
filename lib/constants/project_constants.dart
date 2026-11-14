/// Single source of truth for the collection UI + owner form.
/// Extend this list only here.
///
/// The first entry is used as the default category in the owner upload form.
const projectCategories = ['Web Project', 'Web App (Dart)', 'Android App'];

/// Legacy values that used to live in [projectCategories].
///
/// They are NO LONGER offered in the filter chips or the upload dropdown, but
/// they stay here because the value is persisted in Firestore: existing
/// documents still carry `category: 'Mobile App' / 'Python' / ...`. Those
/// projects keep showing up under "All" (they are not deleted), they just have
/// no dedicated chip.
///
/// To actually drop them: migrate those documents' `category` in the Firestore
/// console FIRST, then delete the entries here in the same release.
const legacyProjectCategories = [
  'Mobile App',
  'Python',
  'Java',
  'PHP',
  'Other',
];

/// Every category value the app still understands when reading Firestore
/// documents (current + legacy). Used by [forProjectCategory] style lookups
/// that must never return null for an old document.
const allKnownProjectCategories = [
  ...projectCategories,
  ...legacyProjectCategories,
];

/// The student-facing NAME for a stored category value.
///
/// The stored value is never renamed. `'Web App (Dart)'` is what sits in
/// existing Firestore documents, what [CategoryGradient] is keyed by, and what
/// the filter compares against — changing it in [projectCategories] would
/// orphan every existing project and silently break their shimmer colour. Only
/// the visible label changes, which is why this function exists: existing
/// projects keep matching the `Web App` chip with no migration at all.
///
/// Unknown values are returned unchanged, so a category added later still
/// displays rather than disappearing.
String projectCategoryLabel(String stored) => switch (stored) {
  'Web App (Dart)' => 'Web App',
  _ => stored,
};

/// NOTE (Step 9): 'School Project' is left in place ON PURPOSE.
///
/// Removing it here would orphan every existing project document that stores
/// `projectType: 'School Project'` — the value is persisted in Firestore, so
/// editing this list does not migrate anything. It is also the value the OWNER
/// picks in the upload form, so it never implies we are marketing to children;
/// it is a data-compatibility concern, not a marketing one.
///
/// The user-FACING copy was changed instead (Profile, About, Terms, listing):
/// the app now says "College / University" and describes itself as being for
/// college students and adults.
///
/// To actually remove the value later: delete these documents' `projectType`
/// in the Firestore console FIRST, then remove the line here in the same
/// release. Doing it in the other order shows existing projects with a blank
/// type.
const projectTypes = [
  'School Project',
  'College Project',
  'Mini Project',
  'Final Year Project',
];

const maxPreviewImages = 8;
const maxMainFeatures = 20;
const maxShortDescriptionChars = 160;

/// One owner email. Used by the UI to show/hide owner-only buttons/menu.
/// Real enforcement is the Firestore rules and the OWNER_EMAILS secret.
const ownerEmail = 'garavindh249@gmail.com';
