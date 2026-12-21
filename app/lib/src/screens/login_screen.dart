import 'package:material_ui/material_ui.dart';

import '../auth_controller.dart';
import '../config.dart';
import '../theme.dart';
import '../widgets.dart';

/// شاشة الدخول والتفعيل: الحسابات تنشئها الإدارة، والمستخدم يفعّل بكود.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _activationId = TextEditingController();
  final _activationCode = TextEditingController();
  final _newPassword = TextEditingController();
  final _loginForm = GlobalKey<FormState>();
  final _activateForm = GlobalKey<FormState>();
  bool _busy = false;
  bool _showPassword = false;

  @override
  void dispose() {
    for (final c in [
      _identifier,
      _password,
      _activationId,
      _activationCode,
      _newPassword,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) await showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Container(
            height: 300,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.navy, AppColors.navyDark],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
          ),
          PositionedDirectional(
            end: -40,
            top: -30,
            child: Opacity(
              opacity: 0.22,
              child: Image.asset('assets/images/assyrian_sun.png', width: 240),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 52,
                    backgroundColor: Colors.white,
                    backgroundImage: const AssetImage('assets/images/logo.png'),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'تطبيق جامعة المشرق الذكي',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const Text(
                    'كلية هندسة تقنيات الذكاء الاصطناعي',
                    style: TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                  const SizedBox(height: 32),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: DefaultTabController(
                        length: 2,
                        child: Column(
                          children: [
                            const TabBar(
                              labelColor: AppColors.navy,
                              indicatorColor: AppColors.gold,
                              tabs: [
                                Tab(text: 'تسجيل الدخول'),
                                Tab(text: 'تفعيل حساب'),
                              ],
                            ),
                            const SizedBox(height: 20),
                            SizedBox(
                              height: 330,
                              child: TabBarView(
                                children: [_loginTab(), _activateTab()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'الحسابات تُنشأ من إدارة الكلية. إن لم يصلك كود تفعيل راجع الإدارة.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'السيرفر: ${AppConfig.normalizedBaseUrl}',
                    style: TextStyle(color: Colors.grey.shade400, fontSize: 11),
                    textDirection: TextDirection.ltr,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loginTab() {
    return Form(
      key: _loginForm,
      child: Column(
        children: [
          TextFormField(
            controller: _identifier,
            decoration: const InputDecoration(
              labelText: 'الرقم الجامعي أو البريد الجامعي',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            textInputAction: TextInputAction.next,
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'أدخل الرقم الجامعي أو البريد'
                : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _password,
            obscureText: !_showPassword,
            decoration: InputDecoration(
              labelText: 'كلمة المرور',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(
                  _showPassword ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () => setState(() => _showPassword = !_showPassword),
              ),
            ),
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _doLogin(),
            validator: (v) =>
                (v == null || v.isEmpty) ? 'أدخل كلمة المرور' : null,
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: _busy ? null : _doLogin,
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : const Text('دخول'),
          ),
        ],
      ),
    );
  }

  void _doLogin() {
    if (!_loginForm.currentState!.validate()) return;
    _submit(() => widget.auth.login(_identifier.text, _password.text));
  }

  Widget _activateTab() {
    return Form(
      key: _activateForm,
      child: Column(
        children: [
          TextFormField(
            controller: _activationId,
            decoration: const InputDecoration(
              labelText: 'الرقم الجامعي',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            textInputAction: TextInputAction.next,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'أدخل الرقم الجامعي' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _activationCode,
            decoration: const InputDecoration(
              labelText: 'كود التفعيل من الإدارة',
              prefixIcon: Icon(Icons.vpn_key_outlined),
            ),
            textInputAction: TextInputAction.next,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'أدخل كود التفعيل' : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _newPassword,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'عيّن كلمة مرورك',
              helperText: '8 أحرف على الأقل',
              prefixIcon: Icon(Icons.lock_outline),
            ),
            textInputAction: TextInputAction.done,
            validator: (v) =>
                (v == null || v.length < 8) ? '8 أحرف على الأقل' : null,
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy
                ? null
                : () {
                    if (!_activateForm.currentState!.validate()) return;
                    _submit(
                      () => widget.auth.activate(
                        _activationId.text,
                        _activationCode.text,
                        _newPassword.text,
                      ),
                    );
                  },
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2.5,
                    ),
                  )
                : const Text('تفعيل ودخول'),
          ),
        ],
      ),
    );
  }
}
