# Graph Report - AutoMatic-Dialer  (2026-12-10)

## Corpus Check
- 233 files · ~108,419 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 75 file(s) not represented in the graph (top: (none) 11, .plist 11, .xcconfig 10)
- WARNING: 75 of 308 files seen (24%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 3022 nodes · 4410 edges · 144 communities (121 shown, 23 thin omitted)
- Extraction: 99% EXTRACTED · 1% INFERRED · 0% AMBIGUOUS · INFERRED: 42 edges (avg confidence: 0.84)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- AppDatabase Table Schema
- AppDatabase Companion Queries
- Loan Detail View
- Database Table Definitions
- Follow-Up Form View
- Visitation Request View
- Loan Data Models
- RCBC Posting Request Form
- RCBC Posting Model
- Reimbursement View
- Call Log & Break Services
- Dashboard View
- Update Borrower Contact View
- Dialer State
- Location Tracking Service
- Dialer Events & Bloc
- Auth Models
- SharedPrefs Storage Service
- Visit Requests View
- Environment Config
- Hardcore & Frontend Bucket Views
- RCBC Posting Request View
- Linux Runner Entrypoint
- Search Loan View
- Attendance Request View
- App Dependencies (pubspec)
- Login Service
- Tracking Socket Service
- Tracking Task Handler
- Bucket View & Selection
- Dialer Bloc
- Repository Base Classes
- Database Seeder Widget
- Database Seeder Utility
- Dialer Database Integration
- Chat Message Preview View
- Borrower Contact Bloc
- Tracking Bloc
- Profile View
- RCBC Verification Modal
- Routing Plan View
- Chat Models
- Routing Plan Model
- Bucket List Events
- Visit Request Model
- Local Messages View
- App Entrypoint Binding
- DialerView
- Local Conversation View
- Borrower Contact State
- RCBC Posting State
- Chat Template Picker View
- Login View
- Dashboard State
- Visit Request HTTP Service
- Launcher Icon Config
- Connection Warning Overlay
- API Client
- Settings View
- Break Management View
- Call Log Model
- RCBC Posting Events
- Bucket Loan Card Widget
- Reimbursement View State
- App Lifecycle Guard
- AppDatabase Data Classes
- Tracking Log Service
- Main Navigation View
- Loan Card Actions Menu
- Dialer Presenter
- Accounts Bucket Service
- Gesture Error Handler
- Search Loan Navigation
- Dashboard Integration Tests
- Auth Logout Flow
- Dashboard Bloc
- Tracking State
- Borrower Contact Events
- Bucket List State
- Dashboard Events
- Secure Storage Service
- Windows Win32 Window
- Windows Runner Utilities
- Auth Events
- Auth States
- Break Events
- Break State
- Break Session Model
- Auth API Service
- Routing Plan History View
- Win32 Window Sizing
- Borrower Region Events
- Break Bloc
- Loan Assignment Docs
- Win32 Window Core
- Bucket List Bloc
- Auth Bloc
- iOS Runner Tests
- RCBC Posting Bloc
- Loan Assignment Integration Docs
- Sanctum Auth README
- Follow-Up Form Tests
- Bloc Providers
- macOS Plugin Registrant
- iOS AppDelegate
- Web Manifest
- Flutter Window (Win32)
- Flutter Window Messages
- Pubspec Metadata
- Win32 Message Handling
- Pending Locations Table
- Chat Service
- App Shell & Privacy
- Privacy Policy View
- macOS Main Window
- Toast Helper
- Break Event Payloads
- Device ID Service
- Win32 Child Content
- Test Seeder
- Dev Dependencies
- Borrower Country Options
- macOS Window Lifecycle
- macOS AppDelegate
- Analyzer Configuration
- RCBC Posting Filters
- Call Logs Database Tests
- Android MainActivity
- Build Script
- Bucket Type Enum
- Follow-Up Form Widget State
- RCBC Posting Form State
- Search Loan View State
- Visitation Request State
- Flutter SDK Dependency
- Run Script

## God Nodes (most connected - your core abstractions)
1. `dependencies` - 33 edges
2. `AuthBloc` - 31 edges
3. `Win32Window` - 27 edges
4. `BreakBloc` - 26 edges
5. `BucketListBloc` - 22 edges
6. `DashboardBloc` - 20 edges
7. `DialerBloc` - 20 edges
8. `TrackingBloc` - 20 edges
9. `RcbcPostingBloc` - 15 edges
10. `BorrowerContactBloc` - 13 edges

## Surprising Connections (you probably didn't know these)
- `AccountsBucketService` --conceptually_related_to--> `Laravel Sanctum Token Authentication`  [AMBIGUOUS]
  LOAN_ASSIGNMENT_IMPLEMENTATION.md → README.md
- `POST /api/lenderly/dialer/assign-loans` --semantically_similar_to--> `assign-loans API (localhost:8000)`  [INFERRED] [semantically similar]
  LOAN_ASSIGNMENT_IMPLEMENTATION.md → LOAN_ASSIGNMENT_INTEGRATION.md
- `initState` --calls--> `BorrowerContactLoadRequested`  [EXTRACTED]
  lib/views/update_borrower_contact_view.dart → lib/blocs/borrower_contact/borrower_contact_event.dart
- `_pickRegion` --calls--> `BorrowerContactRegionSelected`  [EXTRACTED]
  lib/views/update_borrower_contact_view.dart → lib/blocs/borrower_contact/borrower_contact_event.dart
- `wWinMain()` --calls--> `CreateAndAttachConsole()`  [INFERRED]
  windows/runner/main.cpp → windows/runner/utils.cpp

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Loan Assignment to Phone Dialing Pipeline** — loan_assignment_integration_settingsview, loan_assignment_integration_assignloanstouser, loan_assignment_integration_bucketselectionview, loan_assignment_integration_bucketview, loan_assignment_implementation_flutter_phone_direct_caller [EXTRACTED 1.00]
- **Bucket Taxonomy and Loan Data Model** — loan_assignment_implementation_borrower, loan_assignment_implementation_loanrecord, loan_assignment_implementation_assignmentdata, loan_assignment_implementation_buckettype, loan_assignment_implementation_bucket_color_scheme [INFERRED 0.85]
- **Sanctum Authentication Stack** — readme_loginservice, readme_authapiservice, readme_sharedprefstorageservice, readme_environmentconfig, readme_laravel_sanctum_authentication [EXTRACTED 1.00]

## Communities (144 total, 23 thin omitted)

### Community 0 - "AppDatabase Table Schema"
Cohesion: 0.02
Nodes (97): _, accuracy, actualTableName, _agentNameMeta, allSchemaEntities, _altitudeMeta, _assignedAtMeta, _attemptNotesMeta (+89 more)

### Community 1 - "AppDatabase Companion Queries"
Cohesion: 0.02
Nodes (112): _accuracyMeta, agentName, _alias, aliasedName, allTables, altitude, assignedAt, assignedUserId (+104 more)

### Community 2 - "Loan Detail View"
Cohesion: 0.02
Nodes (101): accountNumber, actionDate, actionPersonName, amount, amountRecovered, approvedAmount, borrowerAddress, borrowerCountryId (+93 more)

### Community 3 - "Database Table Definitions"
Cohesion: 0.02
Nodes (77): accuracy, agentName, altitude, assignedAt, assignedUserId, attemptNotes, attemptNumber, attemptTime (+69 more)

### Community 4 - "Follow-Up Form View"
Cohesion: 0.03
Nodes (72): _actionDate, _addAttachments, _amountCtrl, _amountPreview, _amountType, _amountTypes, _attachments, _attachmentsField (+64 more)

### Community 5 - "Visitation Request View"
Cohesion: 0.03
Nodes (67): _approvalReasons, _attachment, _autoLocateOnOpen, borrowerId, _borrowerIdCtrl, borrowerName, _BorrowerSearchItem, _brgyCtrl (+59 more)

### Community 6 - "Loan Data Models"
Cohesion: 0.03
Nodes (65): accountNumber, additionalData, allRecords, ApiParser, arrearsDays, assignedAt, AssignLoansRequest, AssignmentResponse (+57 more)

### Community 7 - "RCBC Posting Request Form"
Cohesion: 0.03
Nodes (62): _accentColor, _amountCtrl, _attachments, borrowerId, build, _buildCard, _buildField, _buildLoanSelector (+54 more)

### Community 8 - "RCBC Posting Model"
Cohesion: 0.04
Nodes (50): amount, approvedAt, approvedBy, approvedRemarks, archivedAt, archivedBy, archivedRemarks, borrowerFirstName (+42 more)

### Community 9 - "Reimbursement View"
Cohesion: 0.04
Nodes (47): amount, _amountCtrl, approver, _approverCtrl, _attachment, AttachmentSource, build, _categories (+39 more)

### Community 10 - "Call Log & Break Services"
Cohesion: 0.04
Nodes (42): _database, endActiveBreakSession, _endActiveBreakSessions, getActiveBreakSession, getBreakSessionsForDate, getBreakStatisticsForDate, getTodaysBreakSessions, _mapBreakTypeToString (+34 more)

### Community 11 - "Dashboard View"
Cohesion: 0.05
Nodes (33): _activityCard, _amountFmt, _asDouble, _asInt, _breakSummaryCard, _bucketLine, _captureProof, _captureSelfie (+25 more)

### Community 12 - "Update Borrower Contact View"
Cohesion: 0.05
Nodes (33): address, _bloc, borrowerCountryId, borrowerId, borrowerName, city, countryCode, createState (+25 more)

### Community 13 - "Dialer State"
Cohesion: 0.07
Nodes (34): calledContacts, CallEnded, contact, contacts, copyWith, currentContact, DialerError, DialerInitial (+26 more)

### Community 14 - "Location Tracking Service"
Cohesion: 0.05
Nodes (32): _connectivitySubscription, _currentInterval, _db, _deviceId, _flushBatchSize, _flushInFlight, _flushOneByOne, flushPendingLocations (+24 more)

### Community 15 - "Dialer Events & Bloc"
Cohesion: 0.10
Nodes (30): DialerBloc, assignmentData, bucketType, CallEnded, contactId, DialerEvent, FetchNumbers, NextCall (+22 more)

### Community 16 - "Auth Models"
Cohesion: 0.06
Nodes (34): abilities, authenticated, createdAt, departmentId, deviceName, email, expiresAt, firstName (+26 more)

### Community 17 - "SharedPrefs Storage Service"
Cohesion: 0.06
Nodes (32): _authTokenKey, clearAll, clearAuthDataKeepUsername, clearLastUsername, clearUserCredentials, clearUserProfile, clearUserSession, debugPrintAll (+24 more)

### Community 18 - "Visit Requests View"
Cohesion: 0.06
Nodes (28): _accent, build, _busy, _call, _card, createState, _dateFmt, _directions (+20 more)

### Community 19 - "Environment Config"
Cohesion: 0.06
Nodes (27): apiBaseUrl, apiTimeout, authEndpoint, _currentEnvironment, debugMode, defaultDeviceName, enableAnalytics, enableCrashReporting (+19 more)

### Community 20 - "Hardcore & Frontend Bucket Views"
Cohesion: 0.07
Nodes (25): build, _callLogService, createState, dispose, initState, _logManualCall, _makePhoneCall, _openSendMessage (+17 more)

### Community 21 - "RCBC Posting Request View"
Cohesion: 0.06
Nodes (26): RcbcPaymentPosting, _accentColor, _amountFmt, _bgColor, _bloc, build, _buildBody, _chevronTurn (+18 more)

### Community 22 - "Linux Runner Entrypoint"
Cohesion: 0.08
Nodes (13): fl_register_plugins(), main(), my_application_activate(), my_application_class_init(), my_application_dispose(), my_application_init(), my_application_local_command_line(), my_application_new() (+5 more)

### Community 23 - "Search Loan View"
Cohesion: 0.06
Nodes (29): accountNumber, borrowerCity, borrowerId, build, _buildResultCard, _callLogService, createState, _debounce (+21 more)

### Community 24 - "Attendance Request View"
Cohesion: 0.06
Nodes (26): action, _attachment, AttendanceAction, AttendanceRequestView, _AttendanceRequestViewState, _attendanceType, build, _captureAttachment (+18 more)

### Community 25 - "App Dependencies (pubspec)"
Cohesion: 0.06
Nodes (32): dependencies, connectivity_plus, cookie_jar, cupertino_icons, dio, dio_cookie_manager, drift, equatable (+24 more)

### Community 26 - "Login Service"
Cohesion: 0.06
Nodes (28): _authApiService, _authStatusController, authStatusStream, autoLogin, _createUserSession, dispose, _generateToken, getAuthToken (+20 more)

### Community 27 - "Tracking Socket Service"
Cohesion: 0.06
Nodes (28): _activityTimeout, _channel, _channelName, connect, _defaultActivityTimeout, _deviceId, disconnect, _forceReconnect (+20 more)

### Community 28 - "Tracking Task Handler"
Cohesion: 0.07
Nodes (24): _connect, connected, _destroyed, error, fromData, intervalSeconds, _lastError, lastUploadAt (+16 more)

### Community 29 - "Bucket View & Selection"
Cohesion: 0.07
Nodes (24): AssignmentData, assignmentData, BucketSelectionView, build, _buildBucketCard, _buildOverviewRow, _buildStatChip, _formatDateTime (+16 more)

### Community 30 - "Dialer Bloc"
Cohesion: 0.07
Nodes (25): _agentName, _callLogService, close, _currentCallLogId, _currentCallStartTime, _currentIndex, _currentQueue, _currentRemoteCallLogId (+17 more)

### Community 31 - "Repository Base Classes"
Cohesion: 0.08
Nodes (23): BaseRepository, clearAllContacts, fetchAndStoreContacts, getAllContacts, getCalledContactsCount, getContactById, getContactsCount, getPendingContacts (+15 more)

### Community 32 - "Database Seeder Widget"
Cohesion: 0.08
Nodes (24): build, _buildCallDetailRow, _buildCallLogsList, _buildCallLogTile, _callLogs, _callLogService, _clearData, createState (+16 more)

### Community 33 - "Database Seeder Utility"
Cohesion: 0.08
Nodes (20): _callLogService, clearAllData, _createRandomBreakSessions, DatabaseSeeder, _dbIntegration, fullSeed, _generateCallNotes, _generateRandomName (+12 more)

### Community 34 - "Dialer Database Integration"
Cohesion: 0.08
Nodes (23): _callLogService, clearAllData, createSessionStats, DialerDatabaseIntegration, dispose, endBreak, endDialingSession, _ensureInitialized (+15 more)

### Community 35 - "Chat Message Preview View"
Cohesion: 0.08
Nodes (25): _bodyCtrl, borrowerId, borrowerName, borrowerPhone, build, _buildBody, ChatMessagePreviewView, _ChatMessagePreviewViewState (+17 more)

### Community 36 - "Borrower Contact Bloc"
Cohesion: 0.08
Nodes (20): _applyBarangay, _applyCity, _applyCountry, _applyRegion, _asMapList, _barangayName, _cityName, _defaultCountryId (+12 more)

### Community 37 - "Tracking Bloc"
Cohesion: 0.11
Nodes (16): close, _initForegroundTask, _onStartTrackingRequested, _onStopTrackingRequested, _onTaskData, _onTrackingStatusReceived, TrackingBloc, props (+8 more)

### Community 38 - "Profile View"
Cohesion: 0.08
Nodes (24): build, _buildInfoRow, _buildPasswordSection, _buildProfileHeader, _buildSessionInfo, _buildUserInfo, _confirmPwCtrl, createState (+16 more)

### Community 39 - "RCBC Verification Modal"
Cohesion: 0.08
Nodes (23): _amountCtrl, build, _buildError, _buildForm, createState, _currencyFmt, _detailCard, dispose (+15 more)

### Community 40 - "Routing Plan View"
Cohesion: 0.08
Nodes (23): _accent, _body, createState, _dateChip, _error, _init, initialDate, initState (+15 more)

### Community 41 - "Chat Models"
Cohesion: 0.08
Nodes (23): body, borrowerId, ChatLog, ChatTemplate, ChatTemplateCreator, chatTemplateId, createdAt, createdBy (+15 more)

### Community 42 - "Routing Plan Model"
Cohesion: 0.09
Nodes (21): address, borrower, date, distanceKm, dueDate, fromJson, id, isEmpty (+13 more)

### Community 43 - "Bucket List Events"
Cohesion: 0.17
Nodes (20): BucketListBloc, bucket, BucketListEvent, BucketListLoad, BucketListLoadMore, BucketListSearch, props, query (+12 more)

### Community 44 - "Visit Request Model"
Cohesion: 0.09
Nodes (21): address, borrowerId, borrowerName, borrowerPhone, cancelReason, completedAt, createdAt, _date (+13 more)

### Community 45 - "Local Messages View"
Cohesion: 0.09
Nodes (19): address, build, _buildConversationList, _buildConversations, _ConversationSummary, createState, dispose, _formatDate (+11 more)

### Community 46 - "App Entrypoint Binding"
Cohesion: 0.10
Nodes (12): _AppLifecycleGuardWrapper, _AppLifecycleGuardWrapperState, bootError, child, createState, dispose, _errorMessage, _GestureErrorWrapper (+4 more)

### Community 47 - "DialerView"
Cohesion: 0.10
Nodes (19): build, _buildCallEndedView, _buildCurrentContactCard, _buildDialingInProgressView, _buildNoteSavedView, _buildProgressIndicator, _buildStatusChip, createState (+11 more)

### Community 48 - "Local Conversation View"
Cohesion: 0.10
Nodes (18): address, body, build, _ChatBubble, createState, dispose, _formatTime, inboxMessages (+10 more)

### Community 49 - "Borrower Contact State"
Cohesion: 0.09
Nodes (21): barangays, cities, copyWith, countries, countryCode, fromJson, id, isLoadingCountries (+13 more)

### Community 50 - "RCBC Posting State"
Cohesion: 0.12
Nodes (21): RcbcPostingBloc, copyWith, dateFrom, dateTo, hasMore, isLoading, lastPage, message (+13 more)

### Community 51 - "Chat Template Picker View"
Cohesion: 0.10
Nodes (17): borrowerId, borrowerName, borrowerPhone, build, _buildBody, _buildTemplateCard, _chatService, ChatTemplatePickerView (+9 more)

### Community 52 - "Login View"
Cohesion: 0.11
Nodes (13): build, createState, dispose, initState, _loadLastUsername, LoginView, _LoginViewState, _passwordController (+5 more)

### Community 53 - "Dashboard State"
Cohesion: 0.12
Nodes (17): breakSessions, callLogs, copyWith, dailyStats, DashboardError, DashboardInitial, DashboardLoaded, DashboardLoading (+9 more)

### Community 54 - "Visit Request HTTP Service"
Cohesion: 0.11
Nodes (13): AppConfig, version, base, fetch, fetchHistory, _message, RoutingPlanService, base (+5 more)

### Community 55 - "Launcher Icon Config"
Cohesion: 0.11
Nodes (18): flutter_launcher_icons, android, image_path, ios, macos, min_sdk_android, remove_alpha_ios, web (+10 more)

### Community 56 - "Connection Warning Overlay"
Cohesion: 0.11
Nodes (16): build, child, ConnectionWarningOverlay, _ConnectionWarningOverlayState, _connectivitySub, createState, _debounce, dispose (+8 more)

### Community 57 - "API Client"
Cohesion: 0.12
Nodes (10): ApiClient, AppVersionOutdatedException, AuthSessionExpiredException, _checkAuth, minVersion, navigatorKey, post, postMultipart (+2 more)

### Community 58 - "Settings View"
Cohesion: 0.12
Nodes (9): _authToken, build, createState, _formatInterval, _loadUserSession, SettingsView, _SettingsViewState, _showAboutDialog (+1 more)

### Community 59 - "Break Management View"
Cohesion: 0.11
Nodes (15): BreakManagementView, build, _buildActiveBreakActions, _buildBreakHistory, _buildBreakHistoryItem, _buildBreakTypeButton, _buildCurrentBreakCard, _buildInactiveBreakActions (+7 more)

### Community 60 - "Call Log Model"
Cohesion: 0.12
Nodes (16): borrowerName, borrowerPhone, callDuration, CallStatus, CallStatusExtension, callTime, copyWith, fromJson (+8 more)

### Community 61 - "RCBC Posting Events"
Cohesion: 0.16
Nodes (17): ClearRcbcPostingFilters, dateFrom, dateTo, page, perPage, props, query, RcbcPostingEvent (+9 more)

### Community 62 - "Bucket Loan Card Widget"
Cohesion: 0.11
Nodes (15): DialerLoanRecord, _amtFmt, build, _fAmt, _fDate, index, onCallMobile, onCallPhone (+7 more)

### Community 63 - "Reimbursement View State"
Cohesion: 0.13
Nodes (16): DashboardView, _FrontEndViewBody, _HardcoreViewBody, LoanDetailView, _LoanDetailViewState, LocalMessagesView, _LocalMessagesViewState, _PostingCard (+8 more)

### Community 64 - "App Lifecycle Guard"
Cohesion: 0.12
Nodes (11): AppLifecycleGuard, didChangeAppLifecycleState, dispose, initialize, instance, isInBackground, _pauseCallbacks, register (+3 more)

### Community 65 - "AppDatabase Data Classes"
Cohesion: 0.21
Nodes (15): BreakSessionEntry, BreakSessionsCompanion, CallAttemptEntry, CallAttemptsCompanion, CallContactEntry, CallContactsCompanion, CallLogEntry, CallLogsCompanion (+7 more)

### Community 66 - "Tracking Log Service"
Cohesion: 0.12
Nodes (11): _append, error, _file, info, _logFile, _maxBytes, path, _pending (+3 more)

### Community 67 - "Main Navigation View"
Cohesion: 0.12
Nodes (8): build, _buildScreens, _controller, createState, initState, MainNavigationView, _MainNavigationViewState, _navBarsItems

### Community 68 - "Loan Card Actions Menu"
Cohesion: 0.12
Nodes (15): borrowerPhone, build, coMakerName, coMakerPhone, _label, _LoanCardAction, _menuItem, onCallMobile (+7 more)

### Community 69 - "Dialer Presenter"
Cohesion: 0.12
Nodes (10): currentState, _dialerBloc, dispose, hasError, isCallEnded, isDialingInProgress, isLoading, isNoteSaved (+2 more)

### Community 70 - "Accounts Bucket Service"
Cohesion: 0.12
Nodes (15): AccountsBucketService, _assignLoansEndpoint, assignLoansToUser, _dialerDataEndpoint, _dialerStatsEndpoint, getBorrowerIdForLoan, getCoMakerPrioritizedLoansByBucket, getDialableLoansByBucket (+7 more)

### Community 71 - "Gesture Error Handler"
Cohesion: 0.12
Nodes (11): _debouncedCall, _debounceDuration, GestureErrorHandler, GestureErrorHandling, _lastTapTime, safeElevatedButton, safeIconButton, safeInkWell (+3 more)

### Community 72 - "Search Loan Navigation"
Cohesion: 0.12
Nodes (15): _pickTemplate, _quickActionsSection, _openFollowUp, _openLoanDetail, _openFollowUp, _openLoanDetail, _openFollowUpForm, _openUpdateContactForm (+7 more)

### Community 73 - "Dashboard Integration Tests"
Cohesion: 0.13
Nodes (4): main, main, testHost, main

### Community 74 - "Auth Logout Flow"
Cohesion: 0.22
Nodes (11): AuthBloc, AuthCheckRequested, AuthLogoutRequested, showDialog, showLogoutDialog, AuthWrapper, build, _onStateChanged (+3 more)

### Community 75 - "Dashboard Bloc"
Cohesion: 0.13
Nodes (10): _breakService, _callLogService, _loadDialerStats, _onChangeDashboardDate, _onInitializeDashboardServices, _onLoadDashboardData, _onLoadUserSession, _onRefreshDashboardData (+2 more)

### Community 76 - "Tracking State"
Cohesion: 0.18
Nodes (13): error, intervalSeconds, lastUploadAt, message, props, reporting, socketConnected, TrackingActive (+5 more)

### Community 77 - "Borrower Contact Events"
Cohesion: 0.27
Nodes (15): BorrowerContactBloc, BorrowerContactBarangaySelected, BorrowerContactCitySelected, BorrowerContactCountrySelected, BorrowerContactEvent, BorrowerContactLoadRequested, BorrowerContactMessageCleared, BorrowerContactRegionSelected (+7 more)

### Community 78 - "Bucket List State"
Cohesion: 0.17
Nodes (14): BucketListError, BucketListInitial, BucketListLoaded, BucketListLoading, BucketListState, copyWith, currentPage, hasMore (+6 more)

### Community 79 - "Dashboard Events"
Cohesion: 0.29
Nodes (14): DashboardBloc, ChangeDashboardDate, DashboardEvent, InitializeDashboardServices, LoadDashboardData, LoadUserSession, props, RefreshDashboardData (+6 more)

### Community 80 - "Secure Storage Service"
Cohesion: 0.13
Nodes (11): clearAll, clearUserSession, getAuthToken, getUserSession, hasUserSession, _instance, saveUserSession, SecureStorageService (+3 more)

### Community 81 - "Windows Win32 Window"
Cohesion: 0.16
Nodes (5): Win32Window::Show(), EnableNonClientDpiScaling, WindowClassRegistrar, class_registered_, instance_

### Community 82 - "Windows Runner Utilities"
Cohesion: 0.18
Nodes (4): wWinMain(), CreateAndAttachConsole(), GetCommandLineArguments(), Utf8FromUtf16()

### Community 83 - "Auth Events"
Cohesion: 0.18
Nodes (12): AuthAutoLoginRequested, AuthEvent, AuthLoginRequested, AuthStatusChanged, identifier, isAuthenticated, password, props (+4 more)

### Community 84 - "Auth States"
Cohesion: 0.20
Nodes (13): AuthAuthenticated, AuthError, AuthInitial, AuthLoading, AuthState, AuthUnauthenticated, email, loginTime (+5 more)

### Community 85 - "Break Events"
Cohesion: 0.32
Nodes (14): BreakBloc, BreakEvent, CheckActiveBreak, EndBreak, LoadBreakHistory, LoadBreakStatistics, StartBreak, _BreakManagementViewState (+6 more)

### Community 86 - "Break State"
Cohesion: 0.21
Nodes (12): activeBreak, BreakActive, BreakError, breakHistory, BreakInactive, BreakInitial, BreakLoading, BreakState (+4 more)

### Community 87 - "Break Session Model"
Cohesion: 0.15
Nodes (13): BreakType, BreakTypeExtension, copyWith, date, endTime, fromJson, id, isActive (+5 more)

### Community 88 - "Auth API Service"
Cohesion: 0.14
Nodes (10): AuthApiService, createLoginRequest, getUserInfo, login, logout, logoutAll, _secureStorage, testConnection (+2 more)

### Community 89 - "Routing Plan History View"
Cohesion: 0.15
Nodes (11): _accent, _body, build, createState, _error, _history, initState, _load (+3 more)

### Community 90 - "Win32 Window Sizing"
Cohesion: 0.14
Nodes (8): Scale(), Point, x, y, Size, height, width, Win32Window::Win32Window()

### Community 91 - "Borrower Region Events"
Cohesion: 0.15
Nodes (11): barangay, borrowerCountryId, borrowerId, city, country, payload, prefillBarangay, prefillCity (+3 more)

### Community 92 - "Break Bloc"
Cohesion: 0.15
Nodes (9): _agentName, _breakService, _onCheckActiveBreak, _onEndBreak, _onLoadBreakHistory, _onLoadBreakStatistics, _onStartBreak, _userId (+1 more)

### Community 93 - "Loan Assignment Docs"
Cohesion: 0.22
Nodes (13): AssignmentData, Bucket Color Scheme, BucketSelectionView, BucketType Enum, BucketView, DashboardView, flutter_phone_direct_caller, SettingsView (+5 more)

### Community 94 - "Win32 Window Core"
Cohesion: 0.17
Nodes (6): Win32Window::Destroy(), Win32Window::GetClientArea(), Win32Window, child_content_, quit_on_close_, window_handle_

### Community 95 - "Bucket List Bloc"
Cohesion: 0.17
Nodes (7): _bucket, _onLoad, _onLoadMore, _onSearch, _perPage, _searchQuery, _userId

### Community 96 - "Auth Bloc"
Cohesion: 0.17
Nodes (9): _authStatusSubscription, close, _loginService, _onAuthCheckRequested, _onAuthLoginRequested, _onAuthLogoutRequested, _onAuthStatusChanged, _onAutoLoginRequested (+1 more)

### Community 97 - "iOS Runner Tests"
Cohesion: 0.24
Nodes (5): Flutter, RunnerTests, RunnerTests, UIKit, XCTest

### Community 98 - "RCBC Posting Bloc"
Cohesion: 0.17
Nodes (8): _buildQueryString, close, _debounce, _debouncedFetch, _onClearFilters, _onFetch, _onFiltersChanged, _onSearchChanged

### Community 99 - "Loan Assignment Integration Docs"
Cohesion: 0.17
Nodes (9): Account Assignment Card, AccountsBucketService, POST /api/lenderly/dialer/assign-loans, Borrower, assign-loans API (localhost:8000), assignLoansToUser(), getCoMakerPrioritizedLoansByBucket(), getLoansByBucket() (+1 more)

### Community 100 - "Sanctum Auth README"
Cohesion: 0.23
Nodes (11): SharedPrefsStorageService (Integration), AuthApiService, AutoMatic Dialer App, backend_integration_test.dart, EnvironmentConfig, ITDepartment Bypass, Laravel Sanctum Token Authentication, LoginService (+3 more)

### Community 101 - "Follow-Up Form Tests"
Cohesion: 0.17
Nodes (7): buildWidget, main, mockClient, mockSession, pickDate, selectFirstSubject, testSubjects

### Community 102 - "Bloc Providers"
Cohesion: 0.18
Nodes (4): BlocProviders, create, createForTesting, createProvidersList

### Community 103 - "macOS Plugin Registrant"
Cohesion: 0.18
Nodes (10): connectivity_plus, file_picker, file_selector_macos, flutter_secure_storage_macos, Foundation, geolocator_apple, path_provider_foundation, shared_preferences_foundation (+2 more)

### Community 106 - "Web Manifest"
Cohesion: 0.18
Nodes (10): background_color, description, display, icons, name, orientation, prefer_related_applications, short_name (+2 more)

### Community 107 - "Flutter Window (Win32)"
Cohesion: 0.20
Nodes (5): FlutterWindow::OnDestroy(), FlutterWindow, flutter_controller_, project_, Win32Window::OnDestroy()

### Community 109 - "Pubspec Metadata"
Cohesion: 0.20
Nodes (9): description, environment, sdk, flutter, assets, uses-material-design, name, publish_to (+1 more)

### Community 111 - "Pending Locations Table"
Cohesion: 0.39
Nodes (7): BreakSessions, CallAttempts, CallContacts, CallLogs, CallSessions, DailyStats, PendingLocations

### Community 112 - "Chat Service"
Cohesion: 0.22
Nodes (6): ChatService, createChatLog, generateMessage, listTemplates, _logsEndpoint, _templatesEndpoint

### Community 114 - "App Shell & Privacy"
Cohesion: 0.22
Nodes (8): _WarningCard, BucketLoanCard, LoanCardActionsMenu, MyApp, _LoadingScreen, FrontEndView, HardcoreView, PrivacyPolicyView

### Community 115 - "Privacy Policy View"
Cohesion: 0.22
Nodes (8): body, build, _companyAddress, _companyName, _contactEmail, _lastUpdated, _Section, title

### Community 116 - "macOS Main Window"
Cohesion: 0.38
Nodes (3): Cocoa, FlutterMacOS, RunnerTests

### Community 117 - "Toast Helper"
Cohesion: 0.29
Nodes (4): bgColor, icon, ShowToast, toast

### Community 118 - "Break Event Payloads"
Cohesion: 0.29
Nodes (4): date, props, reason, type

### Community 119 - "Device ID Service"
Cohesion: 0.29
Nodes (3): DeviceIdService, getOrCreate, _key

### Community 120 - "Win32 Child Content"
Cohesion: 0.40
Nodes (3): RegisterPlugins(), FlutterWindow::OnCreate(), Win32Window::OnCreate()

### Community 121 - "Test Seeder"
Cohesion: 0.33
Nodes (3): fullSeed, main, quickSeed

### Community 122 - "Dev Dependencies"
Cohesion: 0.33
Nodes (6): dev_dependencies, build_runner, drift_dev, flutter_lints, flutter_test, sdk

### Community 123 - "Borrower Country Options"
Cohesion: 0.40
Nodes (4): BorrowerContactState, BorrowerCountryOption, BreakSession, CallLog

### Community 126 - "Analyzer Configuration"
Cohesion: 0.50
Nodes (3): include, linter, rules

### Community 127 - "RCBC Posting Filters"
Cohesion: 0.50
Nodes (4): FetchRcbcPostings, initState, _loadNextPage, _refreshWithCurrentFilters

## Ambiguous Edges - Review These
- `Laravel Sanctum Token Authentication` → `AccountsBucketService`  [AMBIGUOUS]
  LOAN_ASSIGNMENT_IMPLEMENTATION.md · relation: conceptually_related_to
- `DashboardView` → `BucketSelectionView (Integration)`  [AMBIGUOUS]
  LOAN_ASSIGNMENT_IMPLEMENTATION.md · relation: conceptually_related_to

## Knowledge Gaps
- **1853 isolated node(s):** `_loginService`, `_authStatusSubscription`, `_onAuthCheckRequested`, `_onAuthLoginRequested`, `_onAutoLoginRequested` (+1848 more)
  These have ≤1 connection - possible missing edges. (Counts symbols only; 2144 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **23 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Win32Window` connect `Win32 Window Core` to `Windows Header Declarations`, `Flutter Window (Win32)`, `Win32 Message Handling`, `Windows Win32 Window`, `Win32 Child Content`, `Win32 Window Sizing`?**
  _High betweenness centrality (0.033) - this node is a cross-community bridge._
- **What connects `_loginService`, `_authStatusSubscription`, `_onAuthCheckRequested` to the rest of the system?**
  _1853 weakly-connected nodes found - possible missing edges._
- **Should `AppDatabase Table Schema` be split into smaller, more focused modules?**
  _Cohesion score 0.017699115044247787 - nodes in this community are weakly interconnected._
- **Why does `BucketType Enum` connect `Loan Assignment Docs` to `Loan Assignment Integration Docs`, `Loan Data Models`?**
  _High betweenness centrality (0.022) - this node is a cross-community bridge._
- **Should `AppDatabase Companion Queries` be split into smaller, more focused modules?**
  _Cohesion score 0.017699115044247787 - nodes in this community are weakly interconnected._

### Low-confidence Hints
_AMBIGUOUS edges — the extractor was unsure. Verify before acting on these._

- **What is the exact relationship between `Laravel Sanctum Token Authentication` and `AccountsBucketService`?**
  _Edge tagged AMBIGUOUS (relation: conceptually_related_to) - confidence is low._
- **What is the exact relationship between `DashboardView` and `BucketSelectionView (Integration)`?**
  _Edge tagged AMBIGUOUS (relation: conceptually_related_to) - confidence is low._