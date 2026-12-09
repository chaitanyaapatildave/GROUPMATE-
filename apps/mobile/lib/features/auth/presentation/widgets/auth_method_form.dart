import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/app_tokens.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../domain/auth_validators.dart';

/// How the user wants to receive a sign-in code or link.
enum AuthChannel { email, phone }

/// Email (passwordless link) or phone (India OTP) entry form.
///
/// No password field: email sign-in uses a passwordless link (SECURITY §2).
/// The form only validates input; [onSubmit] decides what happens next. It
/// keeps nothing beyond the lifetime of the screen.
class AuthMethodForm extends StatefulWidget {
  const AuthMethodForm({
    super.key,
    required this.onSubmit,
    this.askForName = false,
  });

  /// Called once the visible fields are valid.
  final ValueChanged<AuthChannel> onSubmit;

  /// Also ask for a display name (sign-up).
  final bool askForName;

  @override
  State<AuthMethodForm> createState() => _AuthMethodFormState();
}

class _AuthMethodFormState extends State<AuthMethodForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  AuthChannel _channel = AuthChannel.email;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (_formKey.currentState?.validate() ?? false) {
      widget.onSubmit(_channel);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEmail = _channel == AuthChannel.email;

    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<AuthChannel>(
              segments: const [
                ButtonSegment(
                  value: AuthChannel.email,
                  icon: Icon(Icons.mail_outline),
                  label: Text('Email'),
                ),
                ButtonSegment(
                  value: AuthChannel.phone,
                  icon: Icon(Icons.phone_iphone),
                  label: Text('Phone'),
                ),
              ],
              selected: {_channel},
              showSelectedIcon: false,
              onSelectionChanged: (selection) {
                _formKey.currentState?.reset();
                setState(() => _channel = selection.first);
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            if (widget.askForName) ...[
              AppTextField(
                fieldKey: const ValueKey('auth-name'),
                label: 'Your name',
                hint: 'How your group will see you',
                controller: _name,
                prefixIcon: Icons.person_outline,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                maxLength: AuthValidators.maxNameLength,
                validator: AuthValidators.displayName,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            AnimatedSwitcher(
              duration: AppMotion.short,
              child: isEmail
                  ? AppTextField(
                      key: const ValueKey('email-field'),
                      fieldKey: const ValueKey('auth-email'),
                      label: 'Email address',
                      hint: 'you@example.com',
                      helper:
                          "We'll email you a secure sign-in link. "
                          'No password needed.',
                      controller: _email,
                      prefixIcon: Icons.alternate_email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.email],
                      maxLength: AuthValidators.maxEmailLength,
                      validator: AuthValidators.email,
                      onFieldSubmitted: (_) => _submit(),
                    )
                  : AppTextField(
                      key: const ValueKey('phone-field'),
                      fieldKey: const ValueKey('auth-phone'),
                      label: 'Mobile number',
                      hint: '98765 43210',
                      helper:
                          "We'll send a one-time code by SMS. "
                          'Available for Indian (+91) numbers.',
                      controller: _phone,
                      prefix: Text(
                        '+91  ',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      prefixIcon: Icons.phone_outlined,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [
                        AutofillHints.telephoneNumberNational,
                      ],
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: 10,
                      validator: AuthValidators.indianMobile,
                      onFieldSubmitted: (_) => _submit(),
                    ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _submit,
              child: Text(isEmail ? 'Email me a sign-in link' : 'Send OTP'),
            ),
          ],
        ),
      ),
    );
  }
}
