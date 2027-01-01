import 'dart:ui';
import 'package:flutter/material.dart';
import 'repositories/expense_repository.dart';
import 'repositories/local_expense_repository.dart';
import 'views/dashboard_view.dart';
import 'views/sms_sync_view.dart';
import 'views/upi_split_view.dart';
import 'views/settings_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpenseTrackerApp());
}

class ExpenseTrackerApp extends StatelessWidget {
  const ExpenseTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Money Tracker',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF07090E),
        primaryColor: const Color(0xFF3B82F6),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF3B82F6),
          secondary: Color(0xFF38BDF8),
          surface: Color(0x1F2A2E3B), // Translucent surface base
          error: Color(0xFFF87171),
        ),
        fontFamily: 'Inter',
        useMaterial3: true,
        snackBarTheme: SnackBarThemeData(
          backgroundColor: const Color(0xFF1E222B),
          contentTextStyle: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFF374151), width: 1),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: const MainShell(),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final ExpenseRepository _repository = LocalExpenseRepository();
  int _currentIndex = 0;
  late List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      DashboardView(
        repository: _repository,
        onNavigateToSettings: () => _navigateToPage(3),
      ),
      SmsSyncView(
        repository: _repository,
        onNavigateToSettings: () => _navigateToPage(3),
      ),
      UpiSplitView(repository: _repository),
      SettingsView(repository: _repository),
    ];
  }

  void _navigateToPage(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  Widget _buildGlowBackground(Widget child) {
    return SpaceStarfieldBackground(child: child);
  }

  Widget _buildGlassNavigationBar() {
    return Padding(
      padding: const EdgeInsets.only(left: 24, right: 24, bottom: 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            height: 70,
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(15),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withAlpha(25), width: 1.2),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildNavItem(0, Icons.dashboard_rounded, 'Dashboard'),
                _buildNavItem(1, Icons.sms_rounded, 'SMS Sync'),
                _buildNavItem(2, Icons.call_split, 'Bill Split'),
                _buildNavItem(3, Icons.settings_rounded, 'Settings'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      onTap: () => _navigateToPage(index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            color: isSelected
                ? const Color.fromARGB(255, 140, 217, 255)
                : Colors.grey[400],
            size: 24,
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: isSelected
                  ? const Color.fromARGB(255, 138, 243, 251)
                  : Colors.grey[400],
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: _buildGlowBackground(
        SafeArea(
          bottom: false,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: KeyedSubtree(
              key: ValueKey<int>(_currentIndex),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 95),
                child: _pages[_currentIndex],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildGlassNavigationBar(),
    );
  }
}

class SpaceStarfieldBackground extends StatelessWidget {
  final Widget child;
  const SpaceStarfieldBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 1. Deep Space Obsidian Base Gradient
        Positioned.fill(
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF03050C), // Deep cosmic void
                  Color(0xFF070B18), // Deep galaxy blue
                  Color(0xFF020617), // Deep space slate blue
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ),

        // 2. Cosmic Nebula Radial Haze
        Positioned(
          top: -120,
          right: -80,
          width: 400,
          height: 400,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  const Color(0xFF0284C7).withAlpha(100), // Deep cyan aura
                  const Color(0xFF3B82F6).withAlpha(60),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),

        Positioned(
          bottom: 60,
          left: -120,
          width: 420,
          height: 420,
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  const Color(0xFF1E3A8A).withAlpha(90), // Cosmic deep blue
                  const Color(0xFF0369A1).withAlpha(45), // Sky blue dust
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),

        // 3. CustomPainter: Twinkling Starfield & Hyperspace Streaks
        Positioned.fill(
          child: CustomPaint(
            painter: StarfieldPainter(),
          ),
        ),

        // 4. Subtle backdrop blur
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
            child: Container(color: Colors.black.withAlpha(70)),
          ),
        ),

        // Content
        Positioned.fill(child: child),
      ],
    );
  }
}

class StarfieldPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paintStar = Paint()..style = PaintingStyle.fill;
    final paintStreak = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    final List<Offset> starsSmall = [
      Offset(size.width * 0.12, size.height * 0.08),
      Offset(size.width * 0.85, size.height * 0.14),
      Offset(size.width * 0.45, size.height * 0.22),
      Offset(size.width * 0.92, size.height * 0.35),
      Offset(size.width * 0.18, size.height * 0.42),
      Offset(size.width * 0.76, size.height * 0.48),
      Offset(size.width * 0.32, size.height * 0.62),
      Offset(size.width * 0.88, size.height * 0.75),
      Offset(size.width * 0.08, size.height * 0.82),
      Offset(size.width * 0.64, size.height * 0.89),
      Offset(size.width * 0.28, size.height * 0.15),
      Offset(size.width * 0.68, size.height * 0.05),
      Offset(size.width * 0.54, size.height * 0.38),
      Offset(size.width * 0.22, size.height * 0.72),
      Offset(size.width * 0.82, size.height * 0.92),
      Offset(size.width * 0.38, size.height * 0.96),
    ];

    final List<Offset> starsMedium = [
      Offset(size.width * 0.78, size.height * 0.18),
      Offset(size.width * 0.25, size.height * 0.31),
      Offset(size.width * 0.62, size.height * 0.55),
      Offset(size.width * 0.15, size.height * 0.68),
      Offset(size.width * 0.84, size.height * 0.81),
      Offset(size.width * 0.42, size.height * 0.09),
    ];

    // 1. Draw Small Distant Stars
    paintStar.color = Colors.white.withAlpha(200);
    for (var pos in starsSmall) {
      canvas.drawCircle(pos, 1.2, paintStar);
    }

    // 2. Draw Medium Bright Stars with Cyan Glow
    for (var pos in starsMedium) {
      paintStar.color = const Color(0xFF38BDF8).withAlpha(140);
      canvas.drawCircle(pos, 3.5, paintStar);
      paintStar.color = Colors.white;
      canvas.drawCircle(pos, 1.8, paintStar);
    }

    // 3. Draw Hyperspace Light Streaks (Star Wars warp speed feel)
    final List<Map<String, dynamic>> streaks = [
      {'start': Offset(size.width * 0.65, size.height * 0.12), 'end': Offset(size.width * 0.82, size.height * 0.22), 'color': const Color(0xFF38BDF8)},
      {'start': Offset(size.width * 0.10, size.height * 0.45), 'end': Offset(size.width * 0.28, size.height * 0.55), 'color': const Color(0xFF38BDF8)},
      {'start': Offset(size.width * 0.50, size.height * 0.70), 'end': Offset(size.width * 0.68, size.height * 0.80), 'color': const Color(0xFF2563EB)},
    ];

    for (var s in streaks) {
      paintStreak.color = (s['color'] as Color).withAlpha(90);
      canvas.drawLine(s['start'] as Offset, s['end'] as Offset, paintStreak);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
