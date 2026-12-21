import 'package:flutter/material.dart';
import '../../widgets/cinewords_mark.dart';

class AuthForm extends StatefulWidget {
  const AuthForm(
      {super.key,
      required this.formKey,
      required this.email,
      required this.password,
      required this.loading,
      required this.submit,
      this.name,
      this.openRegistration});
  final GlobalKey<FormState> formKey;
  final TextEditingController email, password;
  final TextEditingController? name;
  final bool loading;
  final VoidCallback submit;
  final VoidCallback? openRegistration;

  @override
  State<AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<AuthForm> {
  bool hidden = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final en = Localizations.localeOf(context).languageCode == 'en';
    final register = widget.name != null;
    final create = en ? 'Create account' : 'Создать аккаунт';
    return Scaffold(
      appBar: register ? AppBar() : null,
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: AutofillGroup(
              child: Form(
                  key: widget.formKey,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(
                            alignment: Alignment.centerLeft,
                            child: CineWordsMark(size: 72)),
                        const SizedBox(height: 26),
                        Text(
                            register
                                ? (en ? 'Join CineWords' : 'Регистрация')
                                : (en ? 'Welcome back' : 'С возвращением'),
                            style: theme.textTheme.headlineLarge),
                        const SizedBox(height: 8),
                        Text(
                            register
                                ? (en
                                    ? 'Save words and track your progress.'
                                    : 'Сохраняйте слова и следите за прогрессом.')
                                : (en
                                    ? 'Sign in to continue learning.'
                                    : 'Войдите, чтобы продолжить обучение.'),
                            style: theme.textTheme.bodyLarge
                                ?.copyWith(color: cs.onSurfaceVariant)),
                        const SizedBox(height: 32),
                        if (register) ...[
                          TextFormField(
                              controller: widget.name,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.name],
                              decoration: InputDecoration(
                                  labelText: en ? 'Name' : 'Имя',
                                  prefixIcon:
                                      const Icon(Icons.person_outline_rounded)),
                              validator: (v) => (v?.trim().length ?? 0) >= 2
                                  ? null
                                  : en
                                      ? 'Enter your name'
                                      : 'Введите имя'),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                            controller: widget.email,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            decoration: InputDecoration(
                                labelText: en ? 'Email' : 'Электронная почта',
                                prefixIcon:
                                    const Icon(Icons.alternate_email_rounded)),
                            validator: (v) => v != null && v.contains('@')
                                ? null
                                : en
                                    ? 'Enter a valid email'
                                    : 'Проверьте адрес почты'),
                        const SizedBox(height: 14),
                        TextFormField(
                            controller: widget.password,
                            obscureText: hidden,
                            autofillHints: [
                              register
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password
                            ],
                            onFieldSubmitted: (_) {
                              if (!widget.loading) widget.submit();
                            },
                            decoration: InputDecoration(
                                labelText: en ? 'Password' : 'Пароль',
                                prefixIcon:
                                    const Icon(Icons.lock_outline_rounded),
                                suffixIcon: IconButton(
                                    tooltip: hidden
                                        ? (en
                                            ? 'Show password'
                                            : 'Показать пароль')
                                        : (en
                                            ? 'Hide password'
                                            : 'Скрыть пароль'),
                                    onPressed: () =>
                                        setState(() => hidden = !hidden),
                                    icon: Icon(hidden
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined))),
                            validator: (v) => (v?.length ?? 0) >= 6
                                ? null
                                : en
                                    ? 'At least 6 characters'
                                    : 'Минимум 6 символов'),
                        const SizedBox(height: 26),
                        FilledButton(
                            onPressed: widget.loading ? null : widget.submit,
                            child: widget.loading
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                        Flexible(
                                            child: Text(register
                                                ? create
                                                : (en ? 'Sign in' : 'Войти'))),
                                        const SizedBox(width: 10),
                                        const Icon(Icons.arrow_forward_rounded,
                                            size: 20)
                                      ])),
                        const SizedBox(height: 10),
                        TextButton(
                            onPressed: widget.loading
                                ? null
                                : register
                                    ? () => Navigator.pop(context)
                                    : widget.openRegistration,
                            child: Text(register
                                ? (en
                                    ? 'Already have an account? Sign in'
                                    : 'Уже есть аккаунт? Войти')
                                : create)),
                      ]))),
        ),
      ))),
    );
  }
}
