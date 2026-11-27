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

/// Domain / use-case tags shown as Explore chips and on the owner form.
/// Fixed order — chips that have zero visible projects are hidden at runtime.
const projectDomains = [
  'E-commerce',
  'Portfolio',
  'Education & Campus',
  'Healthcare',
  'Finance & Tracker',
  'Food & Delivery',
  'Social & Chat',
  'Management System',
  'Other',
];

/// Default domain for new uploads and for legacy documents missing the field.
const defaultProjectDomain = 'Other';

const maxPreviewImages = 8;
const maxMainFeatures = 20;
const maxShortDescriptionChars = 160;

/// Soft limit for each run-guide field. The owner can type past it, but the
/// form shows a live counter and refuses to save until the text is shorter.
const maxRunGuideChars = 10000;

/// Step-format hint shown under BOTH run-guide fields in the owner form.
const kRunGuideStepFormatHelper =
    'Start each step with: Step N – Title. Put commands inside ``` fences. '
    "Use 'Expected Output' before an output block.";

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

/// Standard "how to run" guide text pre-filled by the "Insert standard guide"
/// button in the owner upload form. Both guides describe running a static
/// HTML/JS/CSS project from an extracted ZIP via Python's built-in HTTP server.
///
/// The placeholder `[INDEX.ZIP]` is replaced at insert-time with the actual
/// archive file name when one exists on the project; otherwise it stays as
/// `index.zip`. Same for `[FOLDER]` → folder name derived from the archive.
const kStandardRunGuideWindows = r'''Step 1 – Extract ZIP Folder
1. Right-click [INDEX.ZIP].
2. Select Extract All.
3. Open the extracted [FOLDER] folder.
4. Click Extract.

Step 2 – Open Project in VS Code
1. Open VS Code.
2. Click File → Open Folder.
3. Select the extracted [FOLDER] folder.
4. Click Select Folder.

Step 3 – Open Terminal
Press:
Ctrl + `

Step 4 – Run Project
Type this command

python -m http.server 8000

Expected Output
Serving HTTP on :: port 8000

Step 5 – Open Browser
1. Open any browser.
2. Go to http://localhost:8000.
''';

const kStandardRunGuideLinux = r'''Ubuntu / Linux terminal commands

Step 1 - Extract ZIP Folder
```
unzip index.zip
```

Step 2 - Open Project Folder
```
cd index
```

Step 3 - Open VS Code
```
code .
```

Step 4 - Check Python
```
python3 --version
```

Step 5 - Run Project
```
python3 -m http.server 8000
```

Expected Output
```
Serving HTTP on 0.0.0.0 port 8000
```

Step 6 - Open Browser
```
http://localhost:8000
```
''';
