import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme.dart';

/// Deliberately visual-only login. The callback gets a demo role and a local
/// remember preference; entered account code/password are never sent or saved.
class DemoLoginScreen extends StatefulWidget {
  const DemoLoginScreen({super.key, required this.onEnter});
  final Future<void> Function(bool driver, bool remember) onEnter;
  @override
  State<DemoLoginScreen> createState() => _DemoLoginScreenState();
}

class _DemoLoginScreenState extends State<DemoLoginScreen> {
  final form = GlobalKey<FormState>();
  final code = TextEditingController(text: 'EMP-001');
  final password = TextEditingController(text: '123456');
  bool driver = false, remember = false, hidden = true, busy = false;
  String? error;
  @override
  void dispose() {
    code.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> enter() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onEnter(driver, remember);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'تعذّر فتح الجلسة التجريبية. حاول تاني.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void selectRole(bool value) {
    if (busy) return;
    setState(() {
      driver = value;
      code.text = value ? 'DRV-004' : 'EMP-001';
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    textDirection: TextDirection.ltr,
                    children: [
                      SvgPicture.asset(
                        'assets/brand/symbol.svg',
                        width: 42,
                        height: 42,
                      ),
                      const SizedBox(width: 9),
                      SvgPicture.asset(
                        'assets/brand/logo.svg',
                        width: 148,
                        height: 42,
                      ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF0FF),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'نسخة تجريبية',
                        style: TextStyle(
                          fontSize: 11,
                          color: Brand.blue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'مشوارك بيبدأ من هنا',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'اختار حسابك وجرّب رحلة أريح مع KERNYRA.',
                    style: TextStyle(color: Brand.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 26),
                  Row(
                    children: [
                      Expanded(
                        child: roleCard(
                          false,
                          Icons.person_outline_rounded,
                          'موظف',
                          'تابع رحلتك واركب بسهولة',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: roleCard(
                          true,
                          Icons.directions_bus_outlined,
                          'سائق',
                          'تابع محطاتك وركابك',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          key: const Key('demo-code'),
                          controller: code,
                          enabled: !busy,
                          textDirection: TextDirection.ltr,
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: driver ? 'كود السائق' : 'كود الموظف',
                            prefixIcon: const Icon(
                              Icons.badge_outlined,
                              size: 21,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                            filled: true,
                            fillColor: Brand.background,
                          ),
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? 'اكتب أي كود للتجربة'
                              : null,
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          key: const Key('demo-password'),
                          controller: password,
                          enabled: !busy,
                          obscureText: hidden,
                          textDirection: TextDirection.ltr,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => enter(),
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: 'كلمة المرور التجريبية',
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              size: 21,
                            ),
                            suffixIcon: IconButton(
                              tooltip: hidden
                                  ? 'إظهار كلمة المرور'
                                  : 'إخفاء كلمة المرور',
                              onPressed: () => setState(() => hidden = !hidden),
                              icon: Icon(
                                hidden
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 20,
                              ),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                            filled: true,
                            fillColor: Brand.background,
                          ),
                          validator: (value) => (value ?? '').isEmpty
                              ? 'اكتب أي كلمة مرور للتجربة'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: remember,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => remember = v ?? false),
                          title: const Text(
                            'افتكر الحساب التجريبي على الجهاز',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          key: const Key('demo-enter'),
                          onPressed: busy ? null : enter,
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.arrow_back_rounded, size: 19),
                          label: Text(busy ? 'جاري الفتح…' : 'دخول تجريبي'),
                        ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              error!,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Brand.ink,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.info_outline,
                        color: Brand.blue,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'دخول شكلي للتجربة فقط. أي كود وكلمة مرور هيفتحوا حساب ${driver ? 'محمد عبدالرحمن، السائق' : 'عمر أحمد، الموظف'} التجريبي. البيانات اللي بتكتبها مش بتتبعت ولا بتتحفظ.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Brand.muted,
                            height: 1.8,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'KERNYRA • كل مشوار بداية ليوم أحسن',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Brand.muted, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget roleCard(bool value, IconData icon, String title, String subtitle) {
    final chosen = driver == value;
    return Semantics(
      selected: chosen,
      button: true,
      child: Material(
        color: chosen ? const Color(0xFFEAF0FF) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: chosen ? Brand.blue : Brand.border,
            width: chosen ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: busy ? null : () => selectRole(value),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      color: chosen ? Brand.blue : Brand.muted,
                      size: 26,
                    ),
                    const Spacer(),
                    if (chosen)
                      const Icon(
                        Icons.check_circle,
                        color: Brand.blue,
                        size: 18,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 10, color: Brand.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
