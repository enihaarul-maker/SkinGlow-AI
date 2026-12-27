import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../widgets/editorial_shell.dart';
import 'dashboard_screen.dart';
import 'upload_screen.dart';
import 'history_screen.dart';
import 'profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey _workspaceStackKey = GlobalKey();
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _checkAuthentication();
  }

  Future<void> _checkAuthentication() async {
    final isLoggedIn = await AuthService.instance.isLoggedInBackend();
    if (!isLoggedIn) {
      if (mounted) {
        Navigator.pushReplacementNamed(context, '/login');
      }
      return;
    }

    final user = await AuthService.instance.getCurrentUserFromBackend();
    if (!mounted) return;
    if (user == null) {
      Navigator.pushReplacementNamed(context, '/login');
      return;
    }
  }

  void _onTabChanged(int index) {
    if (_currentIndex != index) {
      setState(() => _currentIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      DashboardScreen(
        isActive: _currentIndex == 0,
        onNavigateTab: _onTabChanged,
      ),
      const UploadScreen(),
      HistoryScreen(isActive: _currentIndex == 2),
      const ProfileScreen(),
    ];

    return EditorialWorkspaceShell(
      currentIndex: _currentIndex,
      onTabSelected: _onTabChanged,
      onOpenIngredients: () => Navigator.pushNamed(context, '/ingredient-checker'),
      onOpenCompare: () => Navigator.pushNamed(context, '/scan-comparison'),
      child: IndexedStack(
        key: _workspaceStackKey,
        sizing: StackFit.expand,
        index: _currentIndex,
        children: screens,
      ),
    );
  }
}
