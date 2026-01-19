import 'dart:convert';
import 'package:flutter/material.dart';
// ImageFilter import removed because global background image is disabled
// import 'dart:ui' show ImageFilter;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:fl_chart/fl_chart.dart';
import 'services/ai_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;

// Runtime storage service will choose Firestore if Firebase initializes, otherwise SharedPreferences.
late final StorageService storage;
late final AuthService authService;
late final FlutterSecureStorage secureStorage;
// Global notifier to enable/disable background image at runtime
// Enabled by default with a subtle presentation
// Turn off the decorative background by default to ensure maximum readability
final ValueNotifier<bool> backgroundEnabled = ValueNotifier<bool>(false);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Load .env if present; continue silently if not
  try {
    await dotenv.load();
  } catch (_) {}

  secureStorage = const FlutterSecureStorage();
  final prefs = await SharedPreferences.getInstance();

  // Initialize auth service
  late AuthService authServiceInstance;

  // Try Firebase, fall back to SharedPreferences
  try {
    await Firebase.initializeApp();
    final firestore = FirebaseFirestore.instance;
    storage = FirestoreStorage(firestore);
    authServiceInstance = AuthService(prefs, firestore: firestore);
    debugPrint(
      '🔥 Storage: FirestoreStorage (Firebase initialized successfully)',
    );
  } catch (e) {
    final prefs = await SharedPreferences.getInstance();
    storage = PrefsStorage(prefs);
    authServiceInstance = AuthService(prefs);
    debugPrint('❌ Firestore unavailable – using PrefsStorage. Error: $e');
  }

  authService = authServiceInstance;

  runApp(const MyApp());
}

/// Admin view of collected feedback entries
class AdminFeedbacksScreen extends StatefulWidget {
  const AdminFeedbacksScreen({super.key});

  @override
  State<AdminFeedbacksScreen> createState() => _AdminFeedbacksScreenState();
}

/// Simple Feedback screen (minimal) so navigation target exists
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _submitting = false;

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() => _submitting = true);
    final user = await authService.getLoggedInUser();
    final feedback = UserFeedback(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: user?.id ?? '',
      userEmail: user?.email ?? '',
      message: text,
      rating: 0,
      timestamp: DateTime.now(),
    );
    await storage.saveFeedback(feedback);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _controller.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Thank you for your feedback')),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Send Feedback')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _controller,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Message',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _submitting ? null : _submit,
                child: _submitting
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Submit Feedback'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminFeedbacksScreenState extends State<AdminFeedbacksScreen> {
  late Future<List<UserFeedback>> _future;

  @override
  void initState() {
    super.initState();
    _future = storage.loadFeedbacks();
  }

  Future<void> _refresh() async {
    setState(() {
      _future = storage.loadFeedbacks();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('User Feedback')),
      body: FutureBuilder<List<UserFeedback>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.data ?? [];
          if (list.isEmpty) return const Center(child: Text('No feedback yet'));
          // Sort latest first
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.separated(
              padding: const EdgeInsets.all(8),
              itemCount: list.length,
              separatorBuilder: (context, index) => const Divider(),
              itemBuilder: (c, i) {
                final f = list[i];
                return ListTile(
                  title: Text(f.message),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 6),
                      Text(
                        'From: ${f.userEmail.isNotEmpty ? f.userEmail : 'Anonymous'}',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Submitted: ${f.timestamp.toString().split('.')[0]}',
                      ),
                    ],
                  ),
                  trailing: f.rating > 0
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${f.rating}'),
                            const Icon(
                              Icons.star,
                              color: Colors.orange,
                              size: 16,
                            ),
                          ],
                        )
                      : null,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Island AidHub',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue.shade600,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        appBarTheme: AppBarTheme(
          elevation: 0,
          centerTitle: true,
          backgroundColor: Colors.blue.shade600,
          foregroundColor: Colors.white,
          toolbarHeight: 64,
          shadowColor: Colors.blue.shade600.withValues(alpha: 0.3),
          surfaceTintColor: Colors.transparent,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 4,
            shadowColor: Colors.blue.shade600.withValues(alpha: 0.4),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.grey.shade300, width: 1),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.blue.shade600, width: 2),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: Colors.red.shade400),
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 14,
          ),
          hintStyle: TextStyle(color: Colors.grey.shade500),
          labelStyle: TextStyle(color: Colors.grey.shade700, fontSize: 14),
        ),
        cardTheme: CardThemeData(
          elevation: 2,
          shadowColor: Colors.black.withValues(alpha: 0.08),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          margin: const EdgeInsets.all(0),
          color: Colors.white,
        ),
        textTheme: TextTheme(
          headlineLarge: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: Colors.grey.shade900,
          ),
          headlineMedium: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.grey.shade800,
          ),
          bodyLarge: TextStyle(fontSize: 16, color: Colors.grey.shade700),
          bodyMedium: TextStyle(fontSize: 14, color: Colors.grey.shade600),
        ),
      ),
      builder: (context, child) {
        return child ?? const SizedBox.shrink();
      },
      home: FutureBuilder<User?>(
        future: authService.getLoggedInUser(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          final user = snapshot.data;
          if (user == null) return const LoginScreen();
          return user.userType == 'admin'
              ? AdminHomePage(user: user)
              : const HomePage();
        },
      ),
    );
  }
}

// Simple admin-specific home page with different navigation
class AdminHomePage extends StatefulWidget {
  final User user;
  const AdminHomePage({super.key, required this.user});

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  int _index = 0;
  int _pending = 0;
  int _approved = 0;
  int _rejected = 0;
  int _unreadNotifications = 0;

  late final List<Widget> _screens;

  Future<void> _loadStats() async {
    final apps = await storage.loadApplications();
    final notifs = await storage.loadNotifications();
    setState(() {
      _pending = apps.where((a) => a.status == 'Pending').length;
      _approved = apps.where((a) => a.status == 'Approved').length;
      _rejected = apps.where((a) => a.status == 'Rejected').length;
      _unreadNotifications = notifs.where((n) => !n.isRead).length;
    });
  }

  @override
  void initState() {
    super.initState();
    _screens = [
      AdminDashboard(),
      const TrackScreen(), // reuse TrackScreen but admin sees approve buttons
      AdminReportsScreen(),
      AdminNotificationsScreen(),
    ];
    _loadStats();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin — Island AidHub'),
        backgroundColor: Colors.blue.shade800,
        elevation: 4,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: const Icon(Icons.feedback),
              tooltip: 'View Feedback',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const AdminFeedbacksScreen(),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Logout',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (BuildContext c) => AlertDialog(
                    title: const Text('Logout'),
                    content: const Text('Are you sure you want to logout?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await authService.logout();
                          if (context.mounted) {
                            Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(
                                builder: (_) => const LoginScreen(),
                              ),
                              (route) => false,
                            );
                          }
                        },
                        child: const Text('Logout'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      body: _screens[_index],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: _index,
          onTap: (i) {
            setState(() => _index = i);
            _loadStats(); // Refresh stats when switching tabs
          },
          backgroundColor: Colors.white,
          selectedItemColor: Colors.blue.shade800,
          unselectedItemColor: Colors.grey.shade600,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
          unselectedLabelStyle: const TextStyle(fontSize: 11),
          items: [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard, size: _index == 0 ? 28 : 24),
              label: 'Dashboard',
              tooltip: 'View statistics and overview',
            ),
            BottomNavigationBarItem(
              icon: Stack(
                children: [
                  Icon(Icons.assignment_turned_in, size: _index == 1 ? 28 : 24),
                  if (_pending > 0)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Colors.red,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          '$_pending',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
              label: 'Applications',
              tooltip:
                  'Pending: $_pending | Approved: $_approved | Rejected: $_rejected',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.assessment, size: _index == 2 ? 28 : 24),
              label: 'Reports',
              tooltip: 'View reports and statistics',
            ),
            BottomNavigationBarItem(
              icon: Stack(
                children: [
                  Icon(Icons.notifications, size: _index == 3 ? 28 : 24),
                  if (_unreadNotifications > 0)
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: Colors.orange,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          '$_unreadNotifications',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
              label: 'Notifications',
              tooltip: 'View notifications',
            ),
          ],
        ),
      ),
    );
  }
}

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<User?>(
      future: authService.getLoggedInUser(),
      builder: (c, userSnapshot) {
        if (!userSnapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final currentUser = userSnapshot.data!;
        return FutureBuilder<List<Application>>(
          future: storage.loadApplications(),
          builder: (c, s) {
            if (!s.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final apps = s.data!;
            final pending = apps.where((a) => a.status == 'Pending').length;
            final approved = apps.where((a) => a.status == 'Approved').length;
            final rejected = apps.where((a) => a.status == 'Rejected').length;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Admin Info Card
                  Card(
                    elevation: 2,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Welcome, Admin!',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    currentUser.fullName,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    currentUser.email,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.blue.shade400,
                                      Colors.blue.shade700,
                                    ],
                                  ),
                                ),
                                child: Icon(
                                  Icons.admin_panel_settings,
                                  color: Colors.white,
                                  size: 32,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Application Statistics',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  // Status Cards
                  Row(
                    children: [
                      Expanded(
                        child: _buildStatCard(
                          'Total',
                          '${apps.length}',
                          Colors.blue,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildStatCard(
                          'Pending',
                          '$pending',
                          Colors.orange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _buildStatCard(
                          'Approved',
                          '$approved',
                          Colors.green,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildStatCard(
                          'Rejected',
                          '$rejected',
                          Colors.red,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildStatCard(String label, String value, Color color) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              color.withValues(alpha: 0.15),
              color.withValues(alpha: 0.05),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});
  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  List<User> _users = [];

  Future<void> _load() async {
    final all = await authService._getAllUsers();
    setState(() => _users = all);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_users.isEmpty) return const Center(child: Text('No users found'));
    return ListView.builder(
      itemCount: _users.length,
      itemBuilder: (c, i) {
        final u = _users[i];
        return ListTile(
          title: Text(u.fullName.isNotEmpty ? u.fullName : u.email),
          subtitle: Text('${u.email} • ${u.userType}'),
        );
      },
    );
  }
}

/// Reports screen showing analytics and statistics for admins
class AdminReportsScreen extends StatelessWidget {
  const AdminReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Application>>(
      future: storage.loadApplications(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snapshot.hasData || snapshot.data == null) {
          return const Center(child: Text('No data available'));
        }

        final apps = snapshot.data!;
        final pending = apps.where((a) => a.status == 'Pending').length;
        final approved = apps.where((a) => a.status == 'Approved').length;
        final rejected = apps.where((a) => a.status == 'Rejected').length;
        final total = apps.length;

        // Demographic breakdowns
        final male = apps.where((a) => a.gender.toLowerCase() == 'male').length;
        final female = apps
            .where((a) => a.gender.toLowerCase() == 'female')
            .length;
        final otherGender = total - male - female;

        // PWD and Senior counts. The model uses `isPvdOrSenior` as a combined flag;
        // Count priority status: use isPvdOrSenior flag for PWD/Senior distinction
        final priority = apps.where((a) => a.isPvdOrSenior).length;
        final regular = apps.length - priority;

        // Group by assistance type
        final assistanceTypes = <String, int>{};
        for (var app in apps) {
          assistanceTypes[app.assistance] =
              (assistanceTypes[app.assistance] ?? 0) + 1;
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Application Analytics Report',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 24),
              const Text(
                'Application Status Overview',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 280,
                child: PieChart(
                  PieChartData(
                    sections: [
                      PieChartSectionData(
                        color: Colors.orange,
                        value: pending.toDouble(),
                        title: 'Pending\n($pending)',
                        radius: 80,
                        titleStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      PieChartSectionData(
                        color: Colors.green,
                        value: approved.toDouble(),
                        title: 'Approved\n($approved)',
                        radius: 80,
                        titleStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      PieChartSectionData(
                        color: Colors.red,
                        value: rejected.toDouble(),
                        title: 'Rejected\n($rejected)',
                        radius: 80,
                        titleStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                    centerSpaceRadius: 50,
                  ),
                ),
              ),
              const SizedBox(height: 32),
              const Text(
                'Assistance Programs Distribution',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.grey.shade50,
                ),
                padding: const EdgeInsets.all(8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: MaterialStateProperty.all(
                      Colors.blue.withValues(alpha: 0.15),
                    ),
                    columns: const [
                      DataColumn(
                        label: Text(
                          'Assistance Program',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      DataColumn(
                        label: Text(
                          'Applications',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        numeric: true,
                      ),
                      DataColumn(
                        label: Text(
                          'Percentage',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        numeric: true,
                      ),
                    ],
                    rows: assistanceTypes.entries.map((e) {
                      final percentage = total > 0
                          ? ((e.value / total) * 100)
                          : 0.0;
                      return DataRow(
                        cells: [
                          DataCell(
                            Text(e.key, style: const TextStyle(fontSize: 13)),
                          ),
                          DataCell(
                            Text(
                              e.value.toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              '${percentage.toStringAsFixed(1)}%',
                              style: TextStyle(
                                color: Colors.blue.shade700,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 32),
              const Text(
                'Demographics Analysis',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 250,
                child: BarChart(
                  BarChartData(
                    barGroups: [
                      BarChartGroupData(
                        x: 0,
                        barRods: [
                          BarChartRodData(
                            toY: male.toDouble(),
                            color: Colors.indigo,
                            width: 40,
                          ),
                        ],
                      ),
                      BarChartGroupData(
                        x: 1,
                        barRods: [
                          BarChartRodData(
                            toY: female.toDouble(),
                            color: Colors.pink,
                            width: 40,
                          ),
                        ],
                      ),
                      BarChartGroupData(
                        x: 2,
                        barRods: [
                          BarChartRodData(
                            toY: otherGender.toDouble(),
                            color: Colors.grey,
                            width: 40,
                          ),
                        ],
                      ),
                    ],
                    titlesData: FlTitlesData(
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (value, meta) {
                            const titles = ['Male', 'Female', 'Other'];
                            return Text(
                              titles[value.toInt()],
                              style: const TextStyle(fontSize: 12),
                            );
                          },
                        ),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (value, meta) {
                            return Text(
                              value.toInt().toString(),
                              style: const TextStyle(fontSize: 10),
                            );
                          },
                        ),
                      ),
                    ),
                    borderData: FlBorderData(show: true),
                    gridData: const FlGridData(show: true),
                  ),
                ),
              ),
              const SizedBox(height: 32),
              const Text(
                'Priority Status',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 250,
                child: BarChart(
                  BarChartData(
                    barGroups: [
                      BarChartGroupData(
                        x: 0,
                        barRods: [
                          BarChartRodData(
                            toY: priority.toDouble(),
                            color: Colors.blue,
                            width: 40,
                          ),
                        ],
                      ),
                      BarChartGroupData(
                        x: 1,
                        barRods: [
                          BarChartRodData(
                            toY: regular.toDouble(),
                            color: Colors.grey.shade400,
                            width: 40,
                          ),
                        ],
                      ),
                    ],
                    titlesData: FlTitlesData(
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (value, meta) {
                            const titles = ['Priority (PWD/Senior)', 'Regular'];
                            return Text(
                              titles[value.toInt()],
                              style: const TextStyle(fontSize: 12),
                            );
                          },
                        ),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (value, meta) {
                            return Text(
                              value.toInt().toString(),
                              style: const TextStyle(fontSize: 10),
                            );
                          },
                        ),
                      ),
                    ),
                    borderData: FlBorderData(show: true),
                    gridData: const FlGridData(show: true),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        );
      },
    );
  }
}

/// Admin Notifications Screen showing all notifications for admins
class AdminNotificationsScreen extends StatefulWidget {
  const AdminNotificationsScreen({super.key});

  @override
  State<AdminNotificationsScreen> createState() =>
      _AdminNotificationsScreenState();
}

class _AdminNotificationsScreenState extends State<AdminNotificationsScreen> {
  late Future<List<AppNotification>> _notificationsFuture;

  @override
  void initState() {
    super.initState();
    _notificationsFuture = storage.loadNotifications();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AppNotification>>(
      future: _notificationsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!snapshot.hasData || snapshot.data!.isEmpty) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.notifications_none, size: 64, color: Colors.grey),
                SizedBox(height: 16),
                Text('No notifications yet'),
              ],
            ),
          );
        }

        final notifications = snapshot.data!;
        // Sort by newest first
        notifications.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        final unreadCount = notifications.where((n) => !n.isRead).length;

        return Column(
          children: [
            if (unreadCount > 0)
              Container(
                padding: const EdgeInsets.all(12),
                color: Colors.orange.shade50,
                child: Row(
                  children: [
                    Icon(Icons.info, color: Colors.orange.shade700),
                    const SizedBox(width: 8),
                    Text(
                      '$unreadCount unread notification${unreadCount != 1 ? 's' : ''}',
                      style: TextStyle(color: Colors.orange.shade700),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: notifications.length,
                itemBuilder: (context, index) {
                  final notif = notifications[index];
                  return Card(
                    margin: const EdgeInsets.all(8),
                    color: notif.isRead ? Colors.white : Colors.blue.shade50,
                    child: Column(
                      children: [
                        ListTile(
                          leading: Icon(
                            notif.type == 'application_submitted'
                                ? Icons.description
                                : Icons.notifications,
                            color: Colors.blue.shade700,
                          ),
                          title: Text(
                            notif.title,
                            style: TextStyle(
                              fontWeight: notif.isRead
                                  ? FontWeight.normal
                                  : FontWeight.bold,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text(notif.message),
                              const SizedBox(height: 4),
                              Text(
                                'From: ${notif.applicantName} (${notif.applicantEmail})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Submitted: ${notif.timestamp.toString().split('.')[0]}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                          trailing: PopupMenuButton<String>(
                            itemBuilder: (BuildContext context) =>
                                <PopupMenuEntry<String>>[
                                  PopupMenuItem<String>(
                                    value: 'unread',
                                    enabled: notif.isRead,
                                    child: const Text('Mark as Unread'),
                                    onTap: notif.isRead
                                        ? () async {
                                            await storage
                                                .markNotificationAsUnread(
                                                  notif.id,
                                                );
                                            setState(() {
                                              _notificationsFuture = storage
                                                  .loadNotifications();
                                            });
                                          }
                                        : null,
                                  ),
                                  PopupMenuItem<String>(
                                    value: 'read',
                                    enabled: !notif.isRead,
                                    child: const Text('Mark as Read'),
                                    onTap: !notif.isRead
                                        ? () async {
                                            await storage
                                                .markNotificationAsRead(
                                                  notif.id,
                                                );
                                            setState(() {
                                              _notificationsFuture = storage
                                                  .loadNotifications();
                                            });
                                          }
                                        : null,
                                  ),
                                  const PopupMenuDivider(),
                                  PopupMenuItem<String>(
                                    value: 'delete',
                                    child: const Text(
                                      'Delete',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                    onTap: () async {
                                      await storage.deleteNotification(
                                        notif.id,
                                      );
                                      setState(() {
                                        _notificationsFuture = storage
                                            .loadNotifications();
                                      });
                                    },
                                  ),
                                ],
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!notif.isRead)
                                  Container(
                                    width: 12,
                                    height: 12,
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.blue.shade700,
                                    ),
                                  ),
                                Icon(
                                  Icons.more_vert,
                                  color: Colors.grey.shade600,
                                ),
                              ],
                            ),
                          ),
                          onTap: !notif.isRead
                              ? () async {
                                  await storage.markNotificationAsRead(
                                    notif.id,
                                  );
                                  setState(() {
                                    _notificationsFuture = storage
                                        .loadNotifications();
                                  });
                                }
                              : null,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class AdminSettings extends StatefulWidget {
  const AdminSettings({super.key});

  @override
  State<AdminSettings> createState() => _AdminSettingsState();
}

class _AdminSettingsState extends State<AdminSettings> {
  bool _backgroundEnabled = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool('background_enabled') ?? true;
    setState(() {
      _backgroundEnabled = enabled;
      _loading = false;
    });
    backgroundEnabled.value = enabled;
  }

  Future<void> _setBackgroundEnabled(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('background_enabled', v);
    backgroundEnabled.value = v;
    setState(() => _backgroundEnabled = v);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Settings & Admin Controls',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'System Information',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  const Text('App: Island AidHub'),
                  const Text('Version: 1.0.0'),
                  const Text('Module: Admin Dashboard'),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 12),
                  const Text(
                    'Admin Controls:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '• Dashboard: View application statistics and quick metrics',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '• Applications: Review and approve/reject applications',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '• Users: View all registered users and their information',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Display',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Enable background image'),
                    subtitle: const Text(
                      'Toggle the Guimaras background image to save bandwidth.',
                    ),
                    value: _backgroundEnabled,
                    onChanged: (v) => _setBackgroundEnabled(v),
                    activeThumbColor: Colors.blue.shade700,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (BuildContext c) => AlertDialog(
                    title: const Text('Logout'),
                    content: const Text('Are you sure you want to logout?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await authService.logout();
                          if (context.mounted) {
                            Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(
                                builder: (_) => const LoginScreen(),
                              ),
                              (route) => false,
                            );
                          }
                        },
                        child: const Text('Logout'),
                      ),
                    ],
                  ),
                );
              },
              icon: const Icon(Icons.logout),
              label: const Text('Logout'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;
  Application? _appToEdit;

  late final List<Widget> screens;

  @override
  void initState() {
    super.initState();
    screens = [
      const HomeScreen(),
      ApplicationScreen(appToEdit: _appToEdit, onEditComplete: _clearEditApp),
      const TrackScreen(),
      const ChatScreen(),
    ];
  }

  void loadApplicationForEdit(Application app) {
    setState(() {
      _appToEdit = app;
      // Rebuild ApplicationScreen with the app to edit
      screens[1] = ApplicationScreen(
        appToEdit: app,
        onEditComplete: _clearEditApp,
      );
    });
  }

  void _clearEditApp() {
    setState(() {
      _appToEdit = null;
      screens[1] = ApplicationScreen(
        appToEdit: null,
        onEditComplete: _clearEditApp,
      );
    });
  }

  void navigateToApplyTab() {
    setState(() => _index = 1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Island AidHub'),
        actions: [
          // About Us button
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: const Icon(Icons.info_outline),
              tooltip: 'About Us',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (BuildContext context) => AlertDialog(
                    title: const Text('About Island Aidhub'),
                    content: SingleChildScrollView(
                      child: Text(
                        'Island Aidhub is a mobile-based platform developed to support the Provincial Social Welfare and Development Office (PSWDO) of Guimaras in improving the Assistance to Individuals in Crisis Situation (AICS) program. By integrating Artificial Intelligence (AI), the system simplifies application processes, validates documents, categorizes beneficiaries accurately, and provides real-time updates to applicants.\nDesigned to reduce delays and minimize repeated visits to the PSWDO office, Island Aidhub ensures faster, more transparent, and more efficient delivery of financial assistance to Guimaras residents in need.',
                        textAlign: TextAlign.justify,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          // Logout button
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Logout',
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (BuildContext context) => AlertDialog(
                    title: const Text('Logout'),
                    content: const Text('Are you sure you want to logout?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await authService.logout();
                          if (context.mounted) {
                            Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(
                                builder: (_) => const LoginScreen(),
                              ),
                              (route) => false,
                            );
                          }
                        },
                        child: const Text('Logout'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          // FAQ button
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: const Icon(Icons.help_outline),
              tooltip: 'FAQ',
              onPressed: () {
                Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const FaqScreen()));
              },
            ),
          ),
          // Feedback button
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: IconButton(
              icon: const Icon(Icons.feedback_outlined),
              tooltip: 'Send Feedback',
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const FeedbackScreen()),
                );
              },
            ),
          ),
        ],
      ),
      body: screens[_index],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.assignment), label: 'Apply'),
          BottomNavigationBarItem(
            icon: Icon(Icons.track_changes),
            label: 'Track',
          ),
          BottomNavigationBarItem(icon: Icon(Icons.chat), label: 'Chat'),
        ],
      ),
    );
  }
}

// Simple application model saved to SharedPreferences
class Application {
  String id;
  String name;
  String dateOfBirth; // new: date of birth
  String mobileNo;
  String address;
  String gender;
  bool isPvdOrSenior; // priority flag
  String assistance; // selected assistance
  String status; // Pending / Approved
  String userId; // User who submitted the application
  bool isPrivate; // Privacy flag: if true, only owner and admins can view

  Application({
    required this.id,
    required this.name,
    required this.dateOfBirth,
    required this.mobileNo,
    required this.address,
    required this.gender,
    required this.isPvdOrSenior,
    required this.assistance,
    this.status = 'Pending',
    this.userId = '',
    this.isPrivate = true, // Default to private for privacy
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'dateOfBirth': dateOfBirth,
    'mobileNo': mobileNo,
    'address': address,
    'gender': gender,
    'isPvdOrSenior': isPvdOrSenior,
    'assistance': assistance,
    'status': status,
    'userId': userId,
    'isPrivate': isPrivate,
  };

  static Application fromJson(Map<String, dynamic> j) => Application(
    id: j['id'],
    name: j['name'],
    dateOfBirth: j['dateOfBirth'] ?? '',
    mobileNo: j['mobileNo'] ?? '',
    address: j['address'],
    gender: j['gender'],
    isPvdOrSenior: j['isPvdOrSenior'] ?? false,
    assistance: j['assistance'],
    status: j['status'] ?? 'Pending',
    userId: j['userId'] as String? ?? '',
    isPrivate: j['isPrivate'] as bool? ?? true,
  );
}

/// Notification model for admin alerts
class AppNotification {
  String id;
  String title;
  String message;
  String type; // 'application_submitted', 'application_approved', etc.
  String applicantName;
  String applicantEmail;
  String applicationId;
  DateTime timestamp;
  bool isRead;

  AppNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    required this.applicantName,
    required this.applicantEmail,
    required this.applicationId,
    required this.timestamp,
    this.isRead = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'message': message,
    'type': type,
    'applicantName': applicantName,
    'applicantEmail': applicantEmail,
    'applicationId': applicationId,
    'timestamp': timestamp.toIso8601String(),
    'isRead': isRead,
  };

  static AppNotification fromJson(Map<String, dynamic> j) => AppNotification(
    id: j['id'] as String,
    title: j['title'] as String,
    message: j['message'] as String,
    type: j['type'] as String,
    applicantName: j['applicantName'] as String,
    applicantEmail: j['applicantEmail'] as String,
    applicationId: j['applicationId'] as String,
    timestamp: DateTime.parse(j['timestamp'] as String),
    isRead: j['isRead'] as bool? ?? false,
  );
}

/// User feedback submitted by users
class UserFeedback {
  String id;
  String userId;
  String userEmail;
  String message;
  int rating; // 1-5, 0 if not provided
  DateTime timestamp;

  UserFeedback({
    required this.id,
    required this.userId,
    required this.userEmail,
    required this.message,
    this.rating = 0,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'userEmail': userEmail,
    'message': message,
    'rating': rating,
    'timestamp': timestamp.toIso8601String(),
  };

  static UserFeedback fromJson(Map<String, dynamic> j) => UserFeedback(
    id: j['id'] as String,
    userId: j['userId'] as String? ?? '',
    userEmail: j['userEmail'] as String? ?? '',
    message: j['message'] as String? ?? '',
    rating: j['rating'] as int? ?? 0,
    timestamp: DateTime.parse(j['timestamp'] as String),
  );
}

/// Storage abstraction used by the app.
abstract class StorageService {
  Future<List<Application>> loadApplications();
  Future<void> saveApplication(Application app);
  Future<void> updateApplication(Application app);
  Future<List<AppNotification>> loadNotifications();
  Future<void> saveNotification(AppNotification notification);
  Future<void> markNotificationAsRead(String notificationId);
  Future<void> markNotificationAsUnread(String notificationId);
  Future<void> deleteNotification(String notificationId);

  // Feedback API
  Future<List<UserFeedback>> loadFeedbacks();
  Future<void> saveFeedback(UserFeedback feedback);
}

class PrefsStorage implements StorageService {
  final SharedPreferences prefs;
  PrefsStorage(this.prefs);

  @override
  Future<List<Application>> loadApplications() async {
    debugPrint('💾 [SharedPrefs] Loading applications...');
    final list = prefs.getStringList('applications') ?? [];
    debugPrint('✅ [SharedPrefs] Loaded ${list.length} applications');
    return list
        .map((s) => Application.fromJson(jsonDecode(s) as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveApplication(Application app) async {
    debugPrint('💾 [SharedPrefs] Saving application: ${app.name}');
    final list = prefs.getStringList('applications') ?? [];
    list.add(jsonEncode(app.toJson()));
    await prefs.setStringList('applications', list);
    debugPrint('✅ [SharedPrefs] Application saved (total: ${list.length})');
  }

  @override
  Future<void> updateApplication(Application app) async {
    debugPrint('💾 [SharedPrefs] Updating application: ${app.id}');
    final list = prefs.getStringList('applications') ?? [];
    final idx = list.indexWhere((s) => jsonDecode(s)['id'] == app.id);
    if (idx >= 0) {
      list[idx] = jsonEncode(app.toJson());
      await prefs.setStringList('applications', list);
      debugPrint('✅ [SharedPrefs] Application updated: ${app.id}');
    } else {
      debugPrint('⚠️ [SharedPrefs] Application not found: ${app.id}');
    }
  }

  @override
  Future<List<AppNotification>> loadNotifications() async {
    debugPrint('💾 [SharedPrefs] Loading notifications...');
    final list = prefs.getStringList('notifications') ?? [];
    debugPrint('✅ [SharedPrefs] Loaded ${list.length} notifications');
    return list
        .map(
          (s) =>
              AppNotification.fromJson(jsonDecode(s) as Map<String, dynamic>),
        )
        .toList();
  }

  @override
  Future<void> saveNotification(AppNotification notification) async {
    debugPrint('💾 [SharedPrefs] Saving notification: ${notification.id}');
    final list = prefs.getStringList('notifications') ?? [];
    list.add(jsonEncode(notification.toJson()));
    await prefs.setStringList('notifications', list);
    debugPrint('✅ [SharedPrefs] Notification saved (total: ${list.length})');
  }

  @override
  Future<void> markNotificationAsRead(String notificationId) async {
    debugPrint(
      '💾 [SharedPrefs] Marking notification as read: $notificationId',
    );
    final list = prefs.getStringList('notifications') ?? [];
    final idx = list.indexWhere((s) => jsonDecode(s)['id'] == notificationId);
    if (idx >= 0) {
      final notif = AppNotification.fromJson(
        jsonDecode(list[idx]) as Map<String, dynamic>,
      );
      notif.isRead = true;
      list[idx] = jsonEncode(notif.toJson());
      await prefs.setStringList('notifications', list);
      debugPrint(
        '✅ [SharedPrefs] Notification marked as read: $notificationId',
      );
    } else {
      debugPrint('⚠️ [SharedPrefs] Notification not found: $notificationId');
    }
  }

  @override
  Future<void> markNotificationAsUnread(String notificationId) async {
    debugPrint(
      '💾 [SharedPrefs] Marking notification as unread: $notificationId',
    );
    final list = prefs.getStringList('notifications') ?? [];
    final idx = list.indexWhere((s) => jsonDecode(s)['id'] == notificationId);
    if (idx >= 0) {
      final notif = AppNotification.fromJson(
        jsonDecode(list[idx]) as Map<String, dynamic>,
      );
      notif.isRead = false;
      list[idx] = jsonEncode(notif.toJson());
      await prefs.setStringList('notifications', list);
      debugPrint(
        '✅ [SharedPrefs] Notification marked as unread: $notificationId',
      );
    } else {
      debugPrint('⚠️ [SharedPrefs] Notification not found: $notificationId');
    }
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    debugPrint('💾 [SharedPrefs] Deleting notification: $notificationId');
    final list = prefs.getStringList('notifications') ?? [];
    list.removeWhere((s) => jsonDecode(s)['id'] == notificationId);
    await prefs.setStringList('notifications', list);
    debugPrint('✅ [SharedPrefs] Notification deleted: $notificationId');
  }

  @override
  Future<List<UserFeedback>> loadFeedbacks() async {
    debugPrint('💾 [SharedPrefs] Loading feedbacks...');
    final list = prefs.getStringList('feedbacks') ?? [];
    debugPrint('✅ [SharedPrefs] Loaded ${list.length} feedbacks');
    return list
        .map(
          (s) => UserFeedback.fromJson(jsonDecode(s) as Map<String, dynamic>),
        )
        .toList();
  }

  @override
  Future<void> saveFeedback(UserFeedback feedback) async {
    debugPrint('💾 [SharedPrefs] Saving feedback: ${feedback.id}');
    final list = prefs.getStringList('feedbacks') ?? [];
    list.add(jsonEncode(feedback.toJson()));
    await prefs.setStringList('feedbacks', list);
    debugPrint('✅ [SharedPrefs] Feedback saved (total: ${list.length})');
  }
}

class FirestoreStorage implements StorageService {
  final FirebaseFirestore firestore;
  FirestoreStorage(this.firestore);

  CollectionReference<Map<String, dynamic>> get _col =>
      firestore.collection('applications');

  @override
  Future<List<Application>> loadApplications() async {
    try {
      debugPrint('📡 [Firestore] Loading applications...');
      final snap = await _col.get();
      debugPrint('✅ [Firestore] Loaded ${snap.docs.length} applications');
      return snap.docs
          .map((d) => Application.fromJson({...d.data(), 'id': d.id}))
          .toList();
    } catch (e) {
      debugPrint('❌ [Firestore] Error loading applications: $e');
      rethrow;
    }
  }

  @override
  Future<void> saveApplication(Application app) async {
    try {
      debugPrint('📡 [Firestore] Saving application: ${app.name}');
      final data = app.toJson();
      data.remove('id');
      final doc = await _col.add(data);
      app.id = doc.id;
      debugPrint('✅ [Firestore] Application saved with ID: ${app.id}');
    } catch (e) {
      debugPrint('❌ [Firestore] Error saving application: $e');
      rethrow;
    }
  }

  @override
  Future<void> updateApplication(Application app) async {
    try {
      debugPrint('📡 [Firestore] Updating application: ${app.id}');
      final id = app.id;
      await _col.doc(id).set(app.toJson());
      debugPrint('✅ [Firestore] Application updated: ${app.id}');
    } catch (e) {
      debugPrint('❌ [Firestore] Error updating application: $e');
      rethrow;
    }
  }

  @override
  Future<List<AppNotification>> loadNotifications() async {
    try {
      debugPrint('📡 [Firestore] Loading notifications...');
      final snap = await firestore.collection('notifications').get();
      debugPrint('✅ [Firestore] Loaded ${snap.docs.length} notifications');
      return snap.docs
          .map((d) => AppNotification.fromJson({...d.data(), 'id': d.id}))
          .toList();
    } catch (e) {
      debugPrint('❌ [Firestore] Error loading notifications: $e');
      rethrow;
    }
  }

  @override
  Future<void> saveNotification(AppNotification notification) async {
    try {
      debugPrint('📡 [Firestore] Saving notification: ${notification.id}');
      final data = notification.toJson();
      data.remove('id');
      final doc = await firestore.collection('notifications').add(data);
      notification.id = doc.id;
      debugPrint(
        '✅ [Firestore] Notification saved with ID: ${notification.id}',
      );
    } catch (e) {
      debugPrint('❌ [Firestore] Error saving notification: $e');
      rethrow;
    }
  }

  @override
  Future<void> markNotificationAsRead(String notificationId) async {
    try {
      debugPrint(
        '📡 [Firestore] Marking notification as read: $notificationId',
      );
      await firestore.collection('notifications').doc(notificationId).update({
        'isRead': true,
      });
      debugPrint('✅ [Firestore] Notification marked as read: $notificationId');
    } catch (e) {
      debugPrint('❌ [Firestore] Error marking notification as read: $e');
      rethrow;
    }
  }

  @override
  Future<void> markNotificationAsUnread(String notificationId) async {
    try {
      debugPrint(
        '📡 [Firestore] Marking notification as unread: $notificationId',
      );
      await firestore.collection('notifications').doc(notificationId).update({
        'isRead': false,
      });
      debugPrint(
        '✅ [Firestore] Notification marked as unread: $notificationId',
      );
    } catch (e) {
      debugPrint('❌ [Firestore] Error marking notification as unread: $e');
      rethrow;
    }
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    try {
      debugPrint('📡 [Firestore] Deleting notification: $notificationId');
      await firestore.collection('notifications').doc(notificationId).delete();
      debugPrint('✅ [Firestore] Notification deleted: $notificationId');
    } catch (e) {
      debugPrint('❌ [Firestore] Error deleting notification: $e');
      rethrow;
    }
  }

  @override
  Future<List<UserFeedback>> loadFeedbacks() async {
    try {
      debugPrint('📡 [Firestore] Loading feedbacks...');
      final snap = await firestore.collection('feedbacks').get();
      debugPrint('✅ [Firestore] Loaded ${snap.docs.length} feedbacks');
      return snap.docs
          .map((d) => UserFeedback.fromJson({...d.data(), 'id': d.id}))
          .toList();
    } catch (e) {
      debugPrint('❌ [Firestore] Error loading feedbacks: $e');
      rethrow;
    }
  }

  @override
  Future<void> saveFeedback(UserFeedback feedback) async {
    final data = feedback.toJson();
    data.remove('id');
    final doc = await firestore.collection('feedbacks').add(data);
    feedback.id = doc.id;
  }
}

/// Simple HTTP-based StorageService that talks to the local Node/Express backend.
class HttpStorage implements StorageService {
  final Uri base;
  final http.Client client;

  HttpStorage(this.base, {http.Client? client})
    : client = client ?? http.Client();

  Uri _u(String path) => base.resolve(path);

  @override
  Future<List<Application>> loadApplications() async {
    final res = await client.get(_u('/applications'));
    if (res.statusCode != 200) return [];
    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => Application.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveApplication(Application app) async {
    final res = await client.post(
      _u('/applications'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(app.toJson()),
    );
    if (res.statusCode == 201) return;
    // In case of non-201, throw to surface the error
    throw Exception('Failed to save application: ${res.statusCode}');
  }

  @override
  Future<void> updateApplication(Application app) async {
    final res = await client.put(
      _u('/applications/${app.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(app.toJson()),
    );
    if (res.statusCode == 200) return;
    throw Exception('Failed to update application: ${res.statusCode}');
  }

  @override
  Future<List<AppNotification>> loadNotifications() async {
    final res = await client.get(_u('/notifications'));
    if (res.statusCode != 200) return [];
    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveNotification(AppNotification notification) async {
    final res = await client.post(
      _u('/notifications'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(notification.toJson()),
    );
    if (res.statusCode == 201) return;
    throw Exception('Failed to save notification: ${res.statusCode}');
  }

  @override
  Future<void> markNotificationAsRead(String notificationId) async {
    // Fetch, modify, and PUT back
    final notifs = await loadNotifications();
    final n = notifs.firstWhere(
      (x) => x.id == notificationId,
      orElse: () => throw Exception('Not found'),
    );
    n.isRead = true;
    final res = await client.put(
      _u('/notifications/$notificationId'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(n.toJson()),
    );
    if (res.statusCode == 200) return;
    throw Exception('Failed to mark notification as read: ${res.statusCode}');
  }

  @override
  Future<void> markNotificationAsUnread(String notificationId) async {
    // Fetch, modify, and PUT back
    final notifs = await loadNotifications();
    final n = notifs.firstWhere(
      (x) => x.id == notificationId,
      orElse: () => throw Exception('Not found'),
    );
    n.isRead = false;
    final res = await client.put(
      _u('/notifications/$notificationId'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(n.toJson()),
    );
    if (res.statusCode == 200) return;
    throw Exception('Failed to mark notification as unread: ${res.statusCode}');
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    final res = await client.delete(_u('/notifications/$notificationId'));
    if (res.statusCode == 200) return;
    throw Exception('Failed to delete notification: ${res.statusCode}');
  }

  @override
  Future<List<UserFeedback>> loadFeedbacks() async {
    final res = await client.get(_u('/feedbacks'));
    if (res.statusCode != 200) return [];
    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => UserFeedback.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> saveFeedback(UserFeedback feedback) async {
    final res = await client.post(
      _u('/feedbacks'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(feedback.toJson()),
    );
    if (res.statusCode == 201) return;
    throw Exception('Failed to save feedback: ${res.statusCode}');
  }
}

// User model
class User {
  String id;
  String email;
  String password; // In real app, this should be hashed
  String fullName;
  String userType; // 'user' or 'admin'
  String createdAt;

  User({
    required this.id,
    required this.email,
    required this.password,
    required this.fullName,
    this.userType = 'user',
    String? createdAt,
  }) : createdAt = createdAt ?? DateTime.now().toIso8601String();

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'password': password,
    'fullName': fullName,
    'userType': userType,
    'createdAt': createdAt,
  };

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String? ?? '',
    email: json['email'] as String? ?? '',
    password: json['password'] as String? ?? '',
    fullName: json['fullName'] as String? ?? '',
    userType: json['userType'] as String? ?? 'user',
    createdAt: json['createdAt'] as String?,
  );
}

// Authentication Service
class AuthService {
  final SharedPreferences prefs;
  final FirebaseFirestore? firestore;
  final firebase_auth.FirebaseAuth _firebaseAuth =
      firebase_auth.FirebaseAuth.instance;

  AuthService(this.prefs, {this.firestore});

  Future<bool> isUserLoggedIn() async {
    return prefs.getString('loggedInUserId') != null;
  }

  Future<User?> getLoggedInUser() async {
    final userId = prefs.getString('loggedInUserId');
    if (userId == null) return null;

    // Check if user is an admin (from Firebase Auth) first
    final currentUser = _firebaseAuth.currentUser;
    if (currentUser != null && currentUser.uid == userId) {
      try {
        final adminDoc = await firestore
            ?.collection('admins')
            .doc(userId)
            .get();
        if (adminDoc?.exists ?? false) {
          final data = adminDoc!.data() as Map<String, dynamic>;
          debugPrint('✅ Retrieved admin user: ${data['email']}');
          return User(
            id: userId,
            email: currentUser.email ?? data['email'] ?? '',
            password: '', // Firebase Auth doesn't expose password
            fullName: data['fullName'] ?? currentUser.displayName ?? '',
            userType: 'admin',
            createdAt: data['createdAt'] as String?,
          );
        } else {
          // Firebase Auth logged in but no admin doc - create it
          debugPrint('📝 Admin profile not found, creating...');
          await firestore?.collection('admins').doc(userId).set({
            'id': userId,
            'email': currentUser.email,
            'fullName': currentUser.displayName ?? 'Admin',
            'userType': 'admin',
            'createdAt': DateTime.now().toIso8601String(),
          });
          return User(
            id: userId,
            email: currentUser.email ?? '',
            password: '',
            fullName: currentUser.displayName ?? 'Admin',
            userType: 'admin',
            createdAt: DateTime.now().toIso8601String(),
          );
        }
      } catch (e) {
        debugPrint('Error checking admin in Firestore: $e');
      }
    }

    // Try to get regular user from Firestore
    if (firestore != null) {
      try {
        final doc = await firestore!.collection('users').doc(userId).get();
        if (doc.exists) {
          debugPrint('✅ Retrieved regular user: ${doc.data()?['email']}');
          return User.fromJson(doc.data() as Map<String, dynamic>);
        }
      } catch (e) {
        debugPrint('Error fetching user from Firestore: $e');
      }
    }

    // Fallback to local storage
    final userJson = prefs.getString('user_$userId');
    if (userJson == null) return null;

    return User.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
  }

  Future<bool> signup(String email, String password, String fullName) async {
    // Check if user already exists
    final users = await _getAllUsers();
    if (users.any((u) => u.email == email)) {
      return false; // User already exists
    }

    final userId = DateTime.now().millisecondsSinceEpoch.toString();
    final user = User(
      id: userId,
      email: email,
      password: password,
      fullName: fullName,
      userType: 'user',
    );

    // Save to Firebase
    if (firestore != null) {
      try {
        await firestore!.collection('users').doc(userId).set(user.toJson());
        debugPrint('✅ User saved to Firestore: $email');
      } catch (e) {
        debugPrint('❌ Error saving user to Firestore: $e');
      }
    }

    // Also save to local storage as backup
    await prefs.setString('user_$userId', jsonEncode(user.toJson()));
    await prefs.setString('loggedInUserId', userId);
    return true;
  }

  Future<bool> login(String email, String password) async {
    // Try Firebase Auth first (for admin accounts)
    try {
      final authResult = await _firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      if (authResult.user != null) {
        final userId = authResult.user!.uid;
        debugPrint('🔐 Firebase Auth success for: $email (UID: $userId)');

        // Check if this admin account exists in Firestore admins collection
        try {
          final adminDoc = await firestore
              ?.collection('admins')
              .doc(userId)
              .get();
          if (adminDoc?.exists ?? false) {
            await prefs.setString('loggedInUserId', userId);
            debugPrint('✅ Admin logged in: $email');
            return true;
          } else {
            // Admin account exists in Firebase Auth but not in Firestore
            // Create the admin document to register this admin
            debugPrint('📝 Creating admin profile in Firestore for: $email');
            await firestore?.collection('admins').doc(userId).set({
              'id': userId,
              'email': email,
              'fullName': authResult.user?.displayName ?? 'Admin',
              'userType': 'admin',
              'createdAt': DateTime.now().toIso8601String(),
            });
            await prefs.setString('loggedInUserId', userId);
            debugPrint('✅ Admin created and logged in: $email');
            return true;
          }
        } catch (e) {
          debugPrint('❌ Error checking/creating admin in Firestore: $e');
          // Firebase Auth succeeded, proceed with login
          await prefs.setString('loggedInUserId', userId);
          debugPrint('✅ Admin logged in (Firestore check failed): $email');
          return true;
        }
      }
    } on firebase_auth.FirebaseAuthException catch (e) {
      debugPrint('❌ Firebase Auth error: ${e.code} - ${e.message}');
    }

    // Try regular users from Firestore
    debugPrint('🔍 Checking regular users in Firestore...');
    final users = await _getAllUsers();
    final user = users.firstWhere(
      (u) => u.email == email && u.password == password,
      orElse: () =>
          User(id: '', email: '', password: '', fullName: '', userType: 'user'),
    );

    if (user.id.isEmpty) {
      debugPrint('❌ Login failed: No matching credentials found');
      return false; // Login failed
    }

    await prefs.setString('loggedInUserId', user.id);
    debugPrint('✅ User logged in: $email');
    return true;
  }

  Future<void> logout() async {
    await _firebaseAuth.signOut();
    await prefs.remove('loggedInUserId');
  }

  Future<List<User>> _getAllUsers() async {
    final users = <User>[];

    // Try to get from Firebase first
    if (firestore != null) {
      try {
        final snapshot = await firestore!.collection('users').get();
        for (var doc in snapshot.docs) {
          users.add(User.fromJson(doc.data()));
        }
        if (users.isNotEmpty) {
          debugPrint('✅ Loaded ${users.length} users from Firestore');
          return users;
        }
      } catch (e) {
        debugPrint('Error fetching users from Firestore: $e');
      }
    }

    // Fallback to local storage
    final userIds = prefs.getKeys().where((k) => k.startsWith('user_'));
    for (var k in userIds) {
      final userJson = prefs.getString(k);
      if (userJson != null) {
        users.add(User.fromJson(jsonDecode(userJson) as Map<String, dynamic>));
      }
    }

    if (users.isNotEmpty) {
      debugPrint('✅ Loaded ${users.length} users from SharedPreferences');
    }

    return users;
  }
}

// Login Screen
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _rememberMe = false;
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadRemembered();
  }

  Future<void> _loadRemembered() async {
    try {
      final savedEmail = await secureStorage.read(key: 'remember_email');
      final savedPassword = await secureStorage.read(key: 'remember_password');
      if (savedEmail != null || savedPassword != null) {
        setState(() {
          if (savedEmail != null) _emailController.text = savedEmail;
          if (savedPassword != null) _passwordController.text = savedPassword;
          _rememberMe = true;
        });
      }
    } catch (_) {
      // ignore
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _login() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    final success = await authService.login(
      _emailController.text.trim(),
      _passwordController.text,
    );

    if (success) {
      try {
        if (_rememberMe) {
          await secureStorage.write(
            key: 'remember_email',
            value: _emailController.text.trim(),
          );
          await secureStorage.write(
            key: 'remember_password',
            value: _passwordController.text,
          );
        } else {
          await secureStorage.delete(key: 'remember_email');
          await secureStorage.delete(key: 'remember_password');
        }
      } catch (_) {}

      final user = await authService.getLoggedInUser();
      if (mounted) {
        if (user != null && user.userType == 'admin') {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => AdminHomePage(user: user)),
            (route) => false,
          );
        } else {
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const HomePage()),
            (route) => false,
          );
        }
      }
    } else {
      setState(() {
        _errorMessage = 'Invalid email or password';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text('Island AidHub Login'),
        centerTitle: true,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 40),
            Center(
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.blue.shade600.withValues(alpha: 0.3),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Colors.blue.shade400, Colors.blue.shade700],
                  ),
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/logo.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Center(
                      child: Text(
                        'IA',
                        style: TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          shadows: [
                            Shadow(
                              blurRadius: 8,
                              color: Colors.black.withValues(alpha: 0.3),
                              offset: const Offset(2, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            Text(
              'Welcome to Island AidHub',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: Colors.grey.shade900,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Assistance to Individuals in Crisis Situation',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontStyle: FontStyle.italic,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 40),
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  border: Border.all(color: Colors.red.shade200, width: 1.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: Colors.red.shade600),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            TextFormField(
              controller: _emailController,
              decoration: InputDecoration(
                labelText: 'Email Address',
                hintText: 'Enter your email',
                prefixIcon: Icon(Icons.email, color: Colors.grey.shade600),
                prefixIconConstraints: const BoxConstraints(minWidth: 50),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _passwordController,
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: 'Enter your password',
                prefixIcon: Icon(Icons.lock, color: Colors.grey.shade600),
                prefixIconConstraints: const BoxConstraints(minWidth: 50),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility
                          : Icons.visibility_off,
                      color: Colors.grey.shade600,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              obscureText: _obscurePassword,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (BuildContext c) => AlertDialog(
                      title: const Text('Forgot Password?'),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'To reset your password, please contact your local PSWDO office or barangay captain with:',
                          ),
                          const SizedBox(height: 12),
                          const Text('• Your email address'),
                          const Text('• Valid ID'),
                          const Text('• Proof of residency'),
                          const SizedBox(height: 12),
                          const Text(
                            'Our admin team will help you regain access to your account.',
                            style: TextStyle(fontStyle: FontStyle.italic),
                          ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('Close'),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(c);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Please visit your local PSWDO office for password reset assistance.',
                                ),
                                duration: Duration(seconds: 4),
                              ),
                            );
                          },
                          child: const Text('Got it'),
                        ),
                      ],
                    ),
                  );
                },
                child: Text(
                  'Forgot password?',
                  style: TextStyle(color: Colors.blue.shade700),
                ),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _isLoading ? null : _login,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                backgroundColor: Colors.blue.shade700,
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(Colors.white),
                      ),
                    )
                  : const Text(
                      'Login',
                      style: TextStyle(fontSize: 16, color: Colors.white),
                    ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('Don\'t have an account? '),
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SignupScreen()),
                  ),
                  child: Text(
                    'Sign up',
                    style: TextStyle(
                      color: Colors.blue.shade700,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// Signup Screen
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  void _signup() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final fullName = '$firstName $lastName'.trim();

    if (email.isEmpty ||
        password.isEmpty ||
        firstName.isEmpty ||
        lastName.isEmpty) {
      setState(() => _errorMessage = 'All fields are required');
      return;
    }

    if (password != confirmPassword) {
      setState(() => _errorMessage = 'Passwords do not match');
      return;
    }

    if (password.length < 6) {
      setState(() => _errorMessage = 'Password must be at least 6 characters');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final success = await authService.signup(email, password, fullName);

    if (success) {
      if (!mounted) return;
      final user = await authService.getLoggedInUser();
      if (!mounted) return;
      if (user != null && user.userType == 'admin') {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => AdminHomePage(user: user)),
          (route) => false,
        );
      } else {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const HomePage()),
          (route) => false,
        );
      }
    } else {
      setState(() {
        _errorMessage = 'Email already exists';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text('Create Account'),
        centerTitle: true,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 16),
            Text(
              'Join Island AidHub',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade900,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Get assistance today',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 32),
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  border: Border.all(color: Colors.red.shade200, width: 1.5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, color: Colors.red.shade600),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: Colors.red.shade700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _firstNameController,
                    decoration: InputDecoration(
                      labelText: 'First Name',
                      hintText: 'First',
                      prefixIcon: Icon(
                        Icons.person,
                        color: Colors.grey.shade600,
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 50),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _lastNameController,
                    decoration: InputDecoration(
                      labelText: 'Last Name',
                      hintText: 'Last',
                      prefixIcon: Icon(
                        Icons.person,
                        color: Colors.grey.shade600,
                      ),
                      prefixIconConstraints: const BoxConstraints(minWidth: 50),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _emailController,
              decoration: InputDecoration(
                labelText: 'Email Address',
                hintText: 'Enter your email',
                prefixIcon: Icon(Icons.email, color: Colors.grey.shade600),
                prefixIconConstraints: const BoxConstraints(minWidth: 50),
              ),
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _passwordController,
              decoration: InputDecoration(
                labelText: 'Password',
                hintText: 'Create a password',
                prefixIcon: Icon(Icons.lock, color: Colors.grey.shade600),
                prefixIconConstraints: const BoxConstraints(minWidth: 50),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility
                          : Icons.visibility_off,
                      color: Colors.grey.shade600,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              obscureText: _obscurePassword,
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: _confirmPasswordController,
              decoration: InputDecoration(
                labelText: 'Confirm Password',
                hintText: 'Confirm your password',
                prefixIcon: Icon(
                  Icons.lock_outline,
                  color: Colors.grey.shade600,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 50),
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: IconButton(
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility
                          : Icons.visibility_off,
                      color: Colors.grey.shade600,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              obscureText: _obscurePassword,
            ),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _isLoading ? null : _signup,
              child: _isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Text('Create Account'),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Already have an account? ',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Sign In'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(height: 60),
            // App logo from image asset
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 6)],
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/logo.png',
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    // Fallback to generated logo if image not found
                    return Container(
                      color: Colors.blue.shade700,
                      child: const Center(
                        child: Text(
                          'IA',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 40),
            // Title - centered welcome message
            const Text(
              'Welcome to Island Aidhub of PSWDO Guimaras',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            // Tagline - centered
            const Text(
              'Insigida nga bulig para sa mga Ka-Isla!',
              textAlign: TextAlign.center,
              style: TextStyle(fontStyle: FontStyle.italic, fontSize: 14),
            ),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }
}

class ApplicationScreen extends StatefulWidget {
  final Application? appToEdit;
  final VoidCallback? onEditComplete;

  const ApplicationScreen({super.key, this.appToEdit, this.onEditComplete});
  @override
  State<ApplicationScreen> createState() => _ApplicationScreenState();
}

class _ApplicationScreenState extends State<ApplicationScreen> {
  final _form = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _dateOfBirth = TextEditingController();
  final _mobileNo = TextEditingController();
  final _address = TextEditingController();
  String _gender = 'Male';
  bool _isPvdOrSenior = false;
  bool _isSenior = false; // Track if selected senior type
  String? _selectedAssistance;
  bool _isEditing = false;
  Application? _editingApp;
  bool _hasSubmitted = false; // Track if application has been submitted
  bool _isPrivate = true; // Privacy toggle: default to private

  final List<String> assistanceTypes = [
    'Medical assistance',
    'Transportation assistance',
    'Burial assistance',
    'Calamity assistance',
    'Food and non-food items',
    'Psychosocial support services',
    'Educational assistance',
    'Livelihood assistance',
  ];

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _dateOfBirth.dispose();
    _mobileNo.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _dateOfBirth.text =
            '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      });
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_selectedAssistance == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an assistance')),
      );
      return;
    }

    // Validate mobile number
    final mobileNo = _mobileNo.text.trim();
    if (mobileNo.isEmpty ||
        mobileNo.length < 10 ||
        !RegExp(r'^[0-9+\-\s()]+$').hasMatch(mobileNo)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid mobile number')),
      );
      return;
    }

    // Validate address is in Guimaras Province
    final addressLower = _address.text.trim().toLowerCase();
    // Accept only the known Guimaras municipalities or the province name
    final guimarasKeywords = [
      'guimaras',
      'jordan',
      'buenavista',
      'nueva valencia',
      'san lorenzo',
      'sibunag',
    ];
    final isGuimarasResident = guimarasKeywords.any(
      (k) => addressLower.contains(k),
    );

    if (!isGuimarasResident) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This app is exclusive to Guimaras Province residents only. '
            'Please provide an address within Guimaras.',
          ),
        ),
      );
      return;
    }

    final app = Application(
      id: _editingApp?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: '${_firstName.text.trim()} ${_lastName.text.trim()}'.trim(),
      dateOfBirth: _dateOfBirth.text.trim(),
      mobileNo: mobileNo,
      address: _address.text.trim(),
      gender: _gender,
      isPvdOrSenior: _isPvdOrSenior,
      assistance: _selectedAssistance!,
      status: _editingApp?.status ?? 'Pending',
      userId:
          _editingApp?.userId ??
          (await authService.getLoggedInUser())?.email ??
          '',
      isPrivate: _isPrivate,
    );

    if (_isEditing && _editingApp != null) {
      await storage.updateApplication(app);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Application updated')));
    } else {
      await storage.saveApplication(app);
      setState(() => _hasSubmitted = true);

      // Create notification for admins
      final user = await authService.getLoggedInUser();
      if (user != null) {
        final notification = AppNotification(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          title: 'New Application Submitted',
          message:
              '${user.fullName} submitted an application for $_selectedAssistance assistance',
          type: 'application_submitted',
          applicantName: user.fullName,
          applicantEmail: user.email,
          applicationId: app.id,
          timestamp: DateTime.now(),
          isRead: false,
        );
        await storage.saveNotification(notification);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Application submitted successfully')),
      );
    }

    if (!_isEditing) {
      _resetForm();
    }
  }

  void _resetForm() {
    _form.currentState!.reset();
    setState(() {
      _selectedAssistance = null;
      _gender = 'Male';
      _isPvdOrSenior = false;
      _isSenior = false;
      _isEditing = false;
      _editingApp = null;
      _firstName.clear();
      _lastName.clear();
      _dateOfBirth.clear();
      _mobileNo.clear();
      _address.clear();
    });
  }

  // ignore: unused_element
  void _editApplication(Application app) {
    final names = app.name.split(' ');
    setState(() {
      _isEditing = true;
      _editingApp = app;
      _firstName.text = names.isNotEmpty ? names[0] : '';
      _lastName.text = names.length > 1 ? names.sublist(1).join(' ') : '';
      _dateOfBirth.text = app.dateOfBirth;
      _mobileNo.text = app.mobileNo;
      _address.text = app.address;
      _gender = app.gender;
      _isPvdOrSenior = app.isPvdOrSenior;
      _selectedAssistance = app.assistance;
    });
    // Show snackbar after build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Edit mode: Update and submit to save')),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    // If an app was passed for editing, load it without showing snackbar yet
    if (widget.appToEdit != null) {
      _isEditing = true;
      _editingApp = widget.appToEdit!;
      // Split the name into first and last name
      final names = widget.appToEdit!.name.split(' ');
      _firstName.text = names.isNotEmpty ? names[0] : '';
      _lastName.text = names.length > 1 ? names.sublist(1).join(' ') : '';
      _dateOfBirth.text = widget.appToEdit!.dateOfBirth;
      _mobileNo.text = widget.appToEdit!.mobileNo;
      _address.text = widget.appToEdit!.address;
      _gender = widget.appToEdit!.gender;
      _isPvdOrSenior = widget.appToEdit!.isPvdOrSenior;
      _selectedAssistance = widget.appToEdit!.assistance;

      // Show snackbar after build
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Edit mode: Update and submit to save')),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<User?>(
      future: authService.getLoggedInUser(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        final user = snapshot.data;
        if (user == null) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock, size: 64, color: Colors.grey),
                const SizedBox(height: 16),
                const Text(
                  'Please login to apply',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'You must be logged in to submit an application',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                    (route) => false,
                  ),
                  child: const Text('Go to Login'),
                ),
              ],
            ),
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User info card - Modern style
              Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              Colors.blue.shade400,
                              Colors.blue.shade700,
                            ],
                          ),
                        ),
                        child: Icon(
                          Icons.account_circle,
                          size: 32,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.fullName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Colors.grey.shade900,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              user.email,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isEditing ? 'Edit Application' : 'Submit Application',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Colors.grey.shade900,
                          ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _firstName,
                            decoration: InputDecoration(
                              labelText: 'First Name',
                              hintText: 'Enter first name',
                              prefixIcon: Icon(
                                Icons.person,
                                color: Colors.grey.shade600,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 50,
                              ),
                            ),
                            validator: (v) =>
                                v == null || v.isEmpty ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _lastName,
                            decoration: InputDecoration(
                              labelText: 'Last Name',
                              hintText: 'Enter last name',
                              prefixIcon: Icon(
                                Icons.person,
                                color: Colors.grey.shade600,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 50,
                              ),
                            ),
                            validator: (v) =>
                                v == null || v.isEmpty ? 'Required' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _dateOfBirth,
                      decoration: InputDecoration(
                        labelText: 'Date of Birth',
                        hintText: 'YYYY-MM-DD',
                        prefixIcon: Icon(
                          Icons.calendar_today,
                          color: Colors.grey.shade600,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 50,
                        ),
                        suffixIcon: Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: IconButton(
                            icon: Icon(
                              Icons.edit_calendar,
                              color: Colors.grey.shade600,
                            ),
                            onPressed: _pickDate,
                          ),
                        ),
                      ),
                      readOnly: true,
                      validator: (v) =>
                          v == null || v.isEmpty ? 'Required' : null,
                      onTap: _pickDate,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _mobileNo,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Mobile No.',
                        hintText: 'e.g., +63 9xx xxx xxxx',
                      ),
                      validator: (v) =>
                          v == null || v.isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _address,
                      decoration: const InputDecoration(
                        labelText: 'Address (Must be in Guimaras Province)',
                        hintText:
                            'e.g., Jordan, Guimaras (Municipality, Guimaras)',
                      ),
                      validator: (v) =>
                          v == null || v.isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _gender,
                      items: const [
                        DropdownMenuItem(value: 'Male', child: Text('Male')),
                        DropdownMenuItem(
                          value: 'Female',
                          child: Text('Female'),
                        ),
                        DropdownMenuItem(value: 'Other', child: Text('Other')),
                      ],
                      onChanged: (v) => setState(() => _gender = v ?? 'Male'),
                      decoration: const InputDecoration(labelText: 'Gender'),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Check if you are:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    // PWD Option
                    Row(
                      children: [
                        Checkbox(
                          value: _isPvdOrSenior && !_isSenior,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _isPvdOrSenior = true;
                                _isSenior = false;
                              } else {
                                _isPvdOrSenior = false;
                              }
                            });
                          },
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text('I am a PWD (Person with Disability)'),
                        ),
                      ],
                    ),
                    // Senior Option
                    Row(
                      children: [
                        Checkbox(
                          value: _isPvdOrSenior && _isSenior,
                          onChanged: (v) {
                            setState(() {
                              if (v == true) {
                                _isPvdOrSenior = true;
                                _isSenior = true;
                              } else {
                                _isPvdOrSenior = false;
                                _isSenior = false;
                              }
                            });
                          },
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'I am a Senior Citizen (60-99 years old)',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Select assistance (choose 1):',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _selectedAssistance,
                      decoration: const InputDecoration(
                        labelText: 'Select assistance',
                      ),
                      items: assistanceTypes
                          .map(
                            (a) => DropdownMenuItem(value: a, child: Text(a)),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _selectedAssistance = v),
                    ),
                    const SizedBox(height: 12),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _isEditing || !_hasSubmitted
                                ? _submit
                                : null,
                            child: Text(
                              _isEditing
                                  ? 'Update Application'
                                  : _hasSubmitted
                                  ? 'Application Already Submitted'
                                  : 'Submit Application',
                            ),
                          ),
                        ),
                        if (_isEditing) ...[
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _resetForm,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.grey,
                            ),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key});
  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  List<Application> _apps = [];
  User? _currentUser;

  Future<void> _load() async {
    final list = await storage.loadApplications();
    final user = await authService.getLoggedInUser();
    if (mounted) {
      setState(() {
        _apps = list;
        _currentUser = user;
      });
    }
  }

  // Admin approval function
  Future<void> _approveApplication(Application app) async {
    if (_currentUser?.userType != 'admin') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Only admins can approve applications')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Approve Application'),
        content: Text('Approve application for ${app.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(c);
              app.status = 'Approved';
              await storage.updateApplication(app);
              await _load();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Application approved successfully'),
                ),
              );
            },
            child: const Text('Approve'),
          ),
        ],
      ),
    );
  }

  // Admin rejection function
  Future<void> _rejectApplication(Application app) async {
    if (_currentUser?.userType != 'admin') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Only admins can reject applications')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reject Application'),
        content: Text('Reject application for ${app.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(c);
              app.status = 'Rejected';
              await storage.updateApplication(app);
              await _load();
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Application rejected')),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
  }

  void _viewApplicationDetails(Application app) {
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Application Details'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildDetailRow('Name', app.name),
              _buildDetailRow('Date of Birth', app.dateOfBirth),
              _buildDetailRow('Mobile No.', app.mobileNo),
              _buildDetailRow('Gender', app.gender),
              _buildDetailRow('Address', app.address),
              _buildDetailRow(
                'Priority Status',
                app.isPvdOrSenior ? 'PWD/Senior' : 'None',
              ),
              _buildDetailRow('Assistance Type', app.assistance),
              _buildDetailRow('Status', app.status),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  // ignore: unused_element
  void _editApplication(Application app) {
    // Access the parent HomePage to navigate to Apply tab and load the app for editing
    final homeState = context.findAncestorStateOfType<_HomePageState>();
    if (homeState != null) {
      homeState.loadApplicationForEdit(app);
      homeState.navigateToApplyTab();
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // Show filter controls and the list
    // First compute visible apps per privacy rules
    final visibleApps = _apps.where((app) {
      final isAdmin = _currentUser?.userType == 'admin';
      final isOwner = app.userId == _currentUser?.email;
      // Show if: admin, or owner, or not private
      return isAdmin || isOwner || !app.isPrivate;
    }).toList();

    return Column(
      children: [
        Expanded(
          child: visibleApps.isEmpty
              ? Center(
                  child: Text(
                    _apps.isEmpty
                        ? 'No submitted applications yet.'
                        : 'No applications match the filter.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: visibleApps.length,
                  itemBuilder: (c, i) {
                    final a = visibleApps[i];
                    final isAdmin = _currentUser?.userType == 'admin';
                    final isPending = a.status == 'Pending';
                    return Card(
                      child: Column(
                        children: [
                          ListTile(
                            title: Row(
                              children: [
                                Expanded(child: Text(a.name)),
                                if (a.isPrivate)
                                  Tooltip(
                                    message:
                                        'Private: Only you and admins can view',
                                    child: Icon(
                                      Icons.lock,
                                      size: 16,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              '${a.assistance}\nStatus: ${a.status}\nDOB: ${a.dateOfBirth}',
                            ),
                            isThreeLine: true,
                            trailing: a.isPvdOrSenior
                                ? const Icon(Icons.star, color: Colors.orange)
                                : null,
                            onTap: () => _viewApplicationDetails(a),
                          ),
                          if (isAdmin && isPending)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: 8.0,
                                right: 8.0,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  ElevatedButton(
                                    onPressed: () => _approveApplication(a),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green,
                                    ),
                                    child: const Text(
                                      'Approve',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: () => _rejectApplication(a),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red,
                                    ),
                                    child: const Text(
                                      'Reject',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final List<Map<String, String>> _messages = [];
  final bool _disabled = false;
  late AiService _aiService;
  String _userContext = ''; // Demographics context for AI

  @override
  void initState() {
    super.initState();
    // Initialize with AI factory (will use remote AI if API key available, otherwise canned)
    _aiService = AiServiceFactory.createService(forceLocal: false);
    _loadUserContext();
  }

  Future<void> _loadUserContext() async {
    try {
      final user = await authService.getLoggedInUser();
      if (user != null) {
        final apps = await storage.loadApplications();
        // Find applications by this user
        final userApps = apps
            .where(
              (app) => app.name.toLowerCase() == user.fullName.toLowerCase(),
            )
            .toList();

        if (userApps.isNotEmpty) {
          final app = userApps.last;
          final List<String> demographics = [];

          demographics.add(app.gender);

          if (app.isPvdOrSenior) {
            demographics.add('Priority (PWD/Senior)');
          }

          demographics.add('Assistance: ${app.assistance}');

          setState(() {
            _userContext = demographics.join(', ');
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading user context: $e');
    }
  }

  final List<String> assistanceKeywords = [
    'medical',
    'transport',
    'burial',
    'calamity',
    'food',
    'psychosocial',
    'educat',
    'livelihood',
    'aics',
    'assistance',
    'application',
    'form',
    'approved',
    'rejected',
    'pending',
    'status',
    'senior',
    'pwd',
    'disability',
    'distribution',
    'benefit',
    'help',
    'how',
    'what',
    'when',
    'where',
    'who',
    'why',
    'apply',
    'document',
    'requirement',
    'aid',
    'crisis',
    'support',
    'need',
  ];

  // Quick suggestion chips to help users know what to ask
  final List<String> _suggestions = [
    'How do I check my application status?',
    'What documents are required to apply?',
    'How to apply for medical assistance?',
    'When will distributions happen?',
  ];

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty || _disabled) return;
    setState(() {
      _messages.add({'sender': 'user', 'text': text});
    });
    _controller.clear();

    // Call AI service immediately - let AI decide if topic is related
    _handleAiResponse(text);
  }

  Future<void> _handleAiResponse(String text) async {
    // Use AI service for replies with user context
    String reply;
    try {
      reply = await _aiService.reply(text, userContext: _userContext);
    } catch (e) {
      reply =
          'I encountered an error while processing your request: $e. Please try again.';
    }

    // Check if AI response suggests the topic is out of scope
    final isOutOfScope =
        reply.toLowerCase().contains('out of scope') ||
        reply.toLowerCase().contains('cannot assist with') ||
        reply.toLowerCase().contains('not about');

    // For non-related topics, show a gentle redirect but don't close chat
    if (isOutOfScope && !_containsAidKeywords(text)) {
      setState(() {
        _messages.add({
          'sender': 'bot',
          'text':
              'I notice your question may not be related to humanitarian aid services. However, I\'m here to help with AICS-related matters! Please ask me about:\n• Application process\n• Assistance types (medical, food, burial, etc.)\n• Eligibility and benefits\n• Status of applications',
        });
      });
      return;
    }

    setState(() {
      _messages.add({'sender': 'bot', 'text': reply});
    });
  }

  bool _containsAidKeywords(String text) {
    final low = text.toLowerCase();
    return assistanceKeywords.any((k) => low.contains(k));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: _messages.length + 1,
            itemBuilder: (c, i) {
              if (i == 0) {
                // greeting at top with user context if available
                String greeting =
                    'Hi! Welcome to Island AidHub! How can I help you?';
                if (_userContext.isNotEmpty) {
                  greeting += '\n(I see you are: $_userContext)';
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Card(
                    color: Colors.blue.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Text(
                        greeting,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ),
                );
              }
              final m = _messages[i - 1];
              final isUser = m['sender'] == 'user';
              return Align(
                alignment: isUser
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isUser ? Colors.blue : Colors.grey[300],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    m['text']!,
                    style: TextStyle(
                      color: isUser ? Colors.white : Colors.black,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (_disabled)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Chat closed — please ask humanitarian-aid related questions only.',
            ),
          ),
        // Suggestion chips to guide users on how to chat
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _suggestions.map((s) {
              return ActionChip(
                label: Text(s, style: const TextStyle(fontSize: 12)),
                onPressed: () {
                  _controller.text = s;
                  _send();
                },
              );
            }).toList(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  enabled: !_disabled,
                  decoration: InputDecoration(
                    hintText: 'Ask about AICS or distributions...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              FloatingActionButton(
                mini: true,
                onPressed: _send,
                child: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class FaqScreen extends StatefulWidget {
  const FaqScreen({super.key});

  @override
  State<FaqScreen> createState() => _FaqScreenState();
}

class _FaqScreenState extends State<FaqScreen> {
  final List<Map<String, String>> faqs = [
    // Application & Process
    {
      'question': 'How do I apply for AICS?',
      'answer':
          'You can apply through the Island AidHub app by:\n1. Tapping the "Apply" tab\n2. Filling in your personal information (name, date of birth, address)\n3. Selecting the type of assistance you need\n4. Submitting the form\n\nAlternatively, you can visit your barangay office for assistance with the application process.',
    },
    {
      'question': 'What is the application process?',
      'answer':
          'The AICS application process involves:\n1. Prepare required documents (valid ID, proof of residency)\n2. Complete the application form with your details\n3. Select the type of assistance needed\n4. Submit the application\n5. Wait for verification and approval\n6. Receive notification when your application is processed',
    },
    {
      'question': 'Where can I submit my application?',
      'answer':
          'You can submit your application through:\n• Island AidHub app (online submission)\n• Your barangay office (in-person)\n• Municipal PSWDO office\n\nVisit your nearest PSWDO office for assistance if needed.',
    },
    {
      'question': 'How long does the application process take?',
      'answer':
          'The application process typically takes 7-14 days from submission to notification. However, processing time may vary depending on:\n• Completeness of submitted documents\n• Volume of applications\n• Type of assistance requested\n\nFor urgent cases, contact your barangay captain.',
    },

    // Documents & Requirements
    {
      'question': 'What documents are required to apply?',
      'answer':
          'Common required documents include:\n• Valid ID (birth certificate, driver\'s license, passport)\n• Proof of residency (barangay certificate, utility bill)\n• Supporting documents based on assistance type:\n  - Medical: receipts, prescriptions, medical certificates\n  - Food/Burial: relevant documents\n  - Others as specified by PSWDO\n\nBring originals and 2 copies to your barangay office.',
    },
    {
      'question': 'What is required proof of residency?',
      'answer':
          'Acceptable proof of residency includes:\n• Barangay Certificate of Residency\n• Utility bill (water, electricity, internet)\n• Lease agreement\n• Bank statement with residential address\n• Affidavit of residency (if other documents unavailable)\n\nDocuments must show your current Guimaras Province address.',
    },

    // Eligibility & Special Cases
    {
      'question': 'Who is eligible for AICS?',
      'answer':
          'You are eligible for AICS if you:\n• Are a resident of Guimaras Province\n• Are facing a crisis situation\n• Meet the income and other criteria set by PSWDO\n• Have valid ID and proof of residency\n\nPriority is given to seniors (60+), PWDs, and families in severe crisis.',
    },
    {
      'question': 'Am I a priority beneficiary?',
      'answer':
          'You are a priority beneficiary if you are:\n• A Senior Citizen (60 years and above)\n• A Person with Disability (PWD)\n• An Indigenous Person (IP)\n• Solo Parent\n• Or other categories set by PSWDO\n\nPriority beneficiaries receive expedited processing and priority in distributions.',
    },
    {
      'question': 'What are the benefits for seniors?',
      'answer':
          'Seniors (60 years and above) benefit from:\n• Priority processing of applications\n• Priority allocation in assistance distributions\n• May qualify for additional emergency assistance\n• Reduced travel burden through barangay coordination\n\nAlways mention your age during application to receive priority status.',
    },
    {
      'question': 'What are the benefits for PWDs?',
      'answer':
          'Persons with Disabilities (PWDs) benefit from:\n• Priority processing of applications\n• Priority allocation in assistance distributions\n• Special consideration for mobility-related assistance\n• Access to psychosocial support services\n\nBring valid PWD ID or medical certificate to avail benefits.',
    },

    // Assistance Types
    {
      'question': 'What types of assistance are available?',
      'answer':
          'AICS provides the following assistance types:\n• Medical Assistance - for healthcare needs\n• Food Assistance - for food and basic necessities\n• Transportation Assistance - for medical travel\n• Burial Assistance - for funeral expenses\n• Calamity Assistance - for disaster relief\n• Livelihood Assistance - for income-generation programs\n• Psychosocial Support - for mental health services\n• Educational Assistance - for school-related needs\n\nSelect the type that best matches your need.',
    },
    {
      'question': 'How do I apply for medical assistance?',
      'answer':
          'To apply for medical assistance:\n1. Prepare medical documents (receipts, prescriptions, certificates)\n2. Fill the application form selecting "Medical Assistance"\n3. Provide details of medical need\n4. If senior or PWD, mention for priority processing\n5. Submit through app or barangay office\n\nMedical assistance covers hospitalization, medicines, and doctor visits.',
    },
    {
      'question': 'How do I apply for food assistance?',
      'answer':
          'To apply for food assistance:\n1. Fill the application form selecting "Food and Non-Food Items"\n2. Explain your food security situation\n3. Provide proof of residency\n4. Submit application\n\nFood assistance is distributed to vulnerable families during distributions scheduled by your municipality.',
    },
    {
      'question': 'What is burial assistance?',
      'answer':
          'Burial Assistance covers funeral and burial expenses including:\n• Funeral arrangement costs\n• Casket and burial plot\n• Death certificate processing\n• Transportation of remains\n\nTo apply, provide:\n• Death certificate\n• Identification of deceased\n• Proof of residency\n• Itemized funeral expenses',
    },
    {
      'question': 'What is livelihood assistance?',
      'answer':
          'Livelihood Assistance helps individuals start or improve income-generating activities through:\n• Skills training programs\n• Business startup capital\n• Equipment or tools\n• Ongoing support and mentoring\n\nTo apply, explain your livelihood plan and how assistance will help your family become self-sufficient.',
    },
    {
      'question': 'What is psychosocial support?',
      'answer':
          'Psychosocial Support Services include:\n• Counseling and mental health services\n• Trauma support for disaster survivors\n• Family conflict resolution\n• Stress management workshops\n• Referral to mental health professionals\n\nContact your barangay PSWDO for available psychosocial services in your area.',
    },

    // Status & Tracking
    {
      'question': 'How do I check my application status?',
      'answer':
          'You can check your status through:\n1. Island AidHub app - "Track" tab (if registered)\n2. Your barangay office - ask the records officer\n3. Municipal PSWDO office\n\nProvide your full name and date of birth for verification. Status updates are also sent via notification.',
    },
    {
      'question': 'What does "Pending" mean?',
      'answer':
          '"Pending" means your application is being reviewed. During this time:\n• Documents are being verified\n• Your eligibility is being assessed\n• Supporting documents may be requested\n\nWait for further notification. Do not submit duplicate applications.',
    },
    {
      'question': 'What does "Approved" mean?',
      'answer':
          '"Approved" means your application has been accepted. You will:\n• Receive notification of approval\n• Be informed of distribution dates and locations\n• Receive your assistance during scheduled distributions\n• Be contacted if additional information is needed',
    },
    {
      'question': 'What does "Rejected" mean?',
      'answer':
          '"Rejected" means your application did not meet AICS criteria. You can:\n• Contact your barangay captain to understand the reason\n• Reapply if your circumstances change\n• Contact PSWDO for clarification\n\nKeep documentation of the decision for your records.',
    },
    {
      'question': 'When will distributions happen?',
      'answer':
          'Distribution schedules vary by municipality. To find out:\n1. Check notifications in Island AidHub app\n2. Contact your barangay captain\n3. Visit your municipal PSWDO office\n4. Ask at your barangay hall\n\nCommon Guimaras municipalities: Jordan, San Lorenzo, Nueva Valencia, Buenavista, Sibunag. Check with your respective municipal office for exact dates.',
    },

    // Contact & Support
    {
      'question': 'Who should I contact for help?',
      'answer':
          'Contact points for assistance:\n1. Barangay Captain - for application and local support\n2. Barangay Health/Social Worker - for guidance\n3. Municipal PSWDO Office - for official matters\n4. Use the Chat feature in Island AidHub app\n\nVisit your barangay hall during office hours for immediate assistance.',
    },
    {
      'question': 'What is PSWDO Guimaras?',
      'answer':
          'PSWDO (Provincial Social Welfare and Development Office) Guimaras is the government agency responsible for:\n• Implementing the AICS program\n• Providing assistance to individuals in crisis\n• Conducting needs assessment and eligibility verification\n• Coordinating with barangay offices\n• Ensuring transparent and efficient service delivery',
    },
    {
      'question': 'Do I need to be a resident of Guimaras?',
      'answer':
          'Yes, AICS is exclusive to residents of Guimaras Province. You must provide:\n• Valid proof of residency (barangay certificate, utility bill)\n• Your current Guimaras address\n\nThe app is designed to serve Guimaras residents only.',
    },
    {
      'question': 'Can I apply online or do I need to visit the barangay?',
      'answer':
          'You have both options:\n• Online: Use Island AidHub app to submit application\n• In-person: Visit your barangay office for assistance\n\nBoth methods are accepted. Choose whichever is more convenient for you.',
    },
  ];

  int expandedIndex = -1;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Frequently Asked Questions')),
      body: ListView.builder(
        padding: const EdgeInsets.all(8),
        itemCount: faqs.length,
        itemBuilder: (context, index) {
          final faq = faqs[index];
          final isExpanded = index == expandedIndex;

          return Card(
            margin: const EdgeInsets.symmetric(vertical: 6),
            child: ExpansionTile(
              title: Text(
                faq['question'] ?? '',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
              trailing: Icon(
                isExpanded ? Icons.expand_less : Icons.expand_more,
                color: Colors.blue.shade600,
              ),
              onExpansionChanged: (expanded) {
                setState(() {
                  expandedIndex = expanded ? index : -1;
                });
              },
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    faq['answer'] ?? '',
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.6,
                      color: Colors.grey,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
