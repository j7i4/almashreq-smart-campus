import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    hide GlobalCupertinoLocalizations, GlobalMaterialLocalizations;

import 'src/api_client.dart';
import 'src/auth_controller.dart';
import 'src/models.dart';
import 'src/screens/admin_screens.dart';
import 'src/screens/finance_screens.dart';
import 'src/screens/lecturer_screens.dart';
import 'src/screens/login_screen.dart';
import 'src/screens/student_screens.dart';
import 'src/theme.dart';
import 'src/widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AlMashreqApp(auth: AuthController(ApiClient())));
}

/// تطبيق جامعة المشرق الذكي — عربي RTL افتراضياً، توجيه حسب الدور.
class AlMashreqApp extends StatefulWidget {
  const AlMashreqApp({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AlMashreqApp> createState() => _AlMashreqAppState();
}

class _AlMashreqAppState extends State<AlMashreqApp> {
  @override
  void initState() {
    super.initState();
    widget.auth.restore();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'جامعة المشرق الذكي',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: AnimatedBuilder(
        animation: widget.auth,
        builder: (context, _) {
          final auth = widget.auth;
          if (auth.restoring) {
            return const Scaffold(body: LoadingView());
          }
          final user = auth.user;
          if (user == null) return LoginScreen(auth: auth);
          return switch (user.role) {
            UserRole.student => StudentShell(auth: auth),
            UserRole.lecturer => LecturerShell(auth: auth),
            UserRole.finance => FinanceShell(auth: auth),
            UserRole.admin => AdminShell(auth: auth),
            UserRole.unknown => Scaffold(
              body: EmptyView(
                message:
                    'دور حسابك غير معروف (${roleLabel(user.role)}). راجع الإدارة.',
                icon: Icons.error_outline,
              ),
            ),
          };
        },
      ),
    );
  }
}
