import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'signup_page.dart';
import 'auth_gate.dart';

class MyLogin extends StatefulWidget {
  const MyLogin({super.key});

  @override
  State<MyLogin> createState() => _MyLoginState();
}

class _MyLoginState extends State<MyLogin> {
  bool rememberMe = false;
  bool loading = false;
  bool _passwordVisible = false;

  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final licenseController = TextEditingController();

  String selectedRole = "pharmacist";

  final RegExp _emailRegex = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
  );

  final RegExp _licenseRegex = RegExp(r'^\d{16}$');

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    licenseController.dispose();
    super.dispose();
  }

  String? _getEmailError(String email) {
    if (email.isEmpty) return "Email is required";
    if (!_emailRegex.hasMatch(email)) return "Enter a valid email address";
    return null;
  }

  String? _getLicenseError(String license) {
    if (license.isEmpty) return "Please enter your License Number to continue";
    if (!_licenseRegex.hasMatch(license))
      return "License number must be exactly 16 digits";
    return null;
  }

  // ── STEP 1: Validate credentials, then send OTP ────────────────────────────
  Future<void> login() async {
    final email = emailController.text.trim();
    final password = passwordController.text.trim();
    final license = licenseController.text.trim();

    // Validate email
    final emailError = _getEmailError(email);
    if (emailError != null) {
      _error(emailError);
      return;
    }

    // Validate password
    if (password.isEmpty) {
      _error("Password is required");
      return;
    }
    if (password.length < 8) {
      _error("Password must be at least 8 characters");
      return;
    }

    // Validate license for regulatory
    if (selectedRole == "regulatory") {
      final licenseError = _getLicenseError(license);
      if (licenseError != null) {
        _error(licenseError);
        return;
      }
    }

    setState(() => loading = true);

    try {
      // Sign out any existing session first
      await Supabase.instance.client.auth.signOut();

      // Try signing in with email + password to verify credentials
      final res = await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: password,
      );

      if (res.user == null)
        throw "Login failed. Please check your credentials.";

      // For regulatory role — also verify license number against DB
      if (selectedRole == "regulatory") {
        final profile = await Supabase.instance.client
            .from('profiles')
            .select('license_number, role')
            .eq('id', res.user!.id)
            .maybeSingle();

        if (profile == null) {
          await Supabase.instance.client.auth.signOut();
          _error("Profile not found");
          setState(() => loading = false);
          return;
        }

        if (profile['role'] != 'regulatory') {
          await Supabase.instance.client.auth.signOut();
          _error("This account is not a Regulatory Authority account");
          setState(() => loading = false);
          return;
        }

        if (profile['license_number'] != license) {
          await Supabase.instance.client.auth.signOut();
          _error("License number does not match our records");
          setState(() => loading = false);
          return;
        }
      }

      // ✅ Credentials are valid!
      // Now sign out and send OTP — OTP verify will re-establish the session
      await Supabase.instance.client.auth.signOut();

      await Supabase.instance.client.auth.signInWithOtp(
        email: email,
        shouldCreateUser: false, // user already exists, don't create a new one
      );

      setState(() => loading = false);

      if (!mounted) return;

      // Show OTP dialog
      _showOtpDialog(email: email);
    } on AuthException catch (e) {
      _error(e.message);
      setState(() => loading = false);
    } catch (e) {
      _error(e.toString());
      setState(() => loading = false);
    }
  }

  // ── STEP 2: OTP verification dialog ───────────────────────────────────────
  void _showOtpDialog({required String email}) {
    final otpCtrl = TextEditingController();
    bool otpError = false;
    bool verifying = false;

    showDialog(
      context: context,
      barrierDismissible:
          false, // user must verify, can't dismiss by tapping outside
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDs) => AlertDialog(
          backgroundColor: const Color(0xFF1A1A2E),
          title: const Row(
            children: [
              Icon(Icons.verified_user, color: Colors.blueAccent),
              SizedBox(width: 8),
              Text(
                'OTP Verification',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Info box showing where OTP was sent
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.blueAccent.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.blueAccent.withOpacity(0.4)),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.email, color: Colors.blueAccent, size: 28),
                    const SizedBox(height: 8),
                    const Text(
                      'OTP sent to your email',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      style: const TextStyle(
                        color: Colors.blueAccent,
                        fontSize: 12,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Check your inbox and enter the 6-digit code below',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // OTP input field
              TextField(
                controller: otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  letterSpacing: 10,
                  fontWeight: FontWeight.bold,
                ),
                onChanged: (_) => setDs(() => otpError = false),
                decoration: InputDecoration(
                  hintText: '------',
                  hintStyle: const TextStyle(
                    color: Colors.white24,
                    fontSize: 26,
                    letterSpacing: 10,
                  ),
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.08),
                  counterStyle: const TextStyle(color: Colors.white38),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),

              // Error message
              if (otpError)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    '❌ Incorrect OTP. Please try again.',
                    style: TextStyle(color: Colors.redAccent, fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ),

              // Resend OTP button
              TextButton(
                onPressed: () async {
                  try {
                    await Supabase.instance.client.auth.signInWithOtp(
                      email: email,
                      shouldCreateUser: false,
                    );
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('✅ OTP resent! Check your email.'),
                          backgroundColor: Colors.green,
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(
                          content: Text('Resend failed: $e'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
                child: const Text(
                  "Didn't receive it? Resend OTP",
                  style: TextStyle(color: Colors.blueAccent, fontSize: 12),
                ),
              ),
            ],
          ),

          actions: [
            // Cancel button — goes back to login screen
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white54),
              ),
            ),

            // Verify button
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blueAccent,
              ),
              icon: verifying
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.check, color: Colors.white, size: 16),
              label: const Text(
                'Verify & Login',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed: verifying
                  ? null
                  : () async {
                      // Must be 6 digits
                      if (otpCtrl.text.trim().length < 6) {
                        setDs(() => otpError = true);
                        return;
                      }

                      setDs(() => verifying = true);

                      try {
                        // Verify the OTP — this re-establishes the Supabase session
                        final res = await Supabase.instance.client.auth
                            .verifyOTP(
                              email: email,
                              token: otpCtrl.text.trim(),
                              type: OtpType.email,
                            );

                        if (res.session == null) {
                          // OTP was wrong or expired
                          setDs(() {
                            otpError = true;
                            verifying = false;
                          });
                          return;
                        }

                        // ✅ OTP verified! Close dialog and go to app
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);

                        await Future.delayed(const Duration(milliseconds: 200));

                        if (!mounted) return;
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(builder: (_) => const AuthGate()),
                          (route) => false,
                        );
                      } on AuthException {
                        setDs(() {
                          otpError = true;
                          verifying = false;
                        });
                      } catch (e) {
                        setDs(() {
                          otpError = true;
                          verifying = false;
                        });
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  // ── Forgot password ────────────────────────────────────────────────────────
  Future<void> forgotPassword() async {
    final email = emailController.text.trim();
    final emailError = _getEmailError(email);
    if (emailError != null) {
      _error("Please enter a valid email first");
      return;
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Password reset email sent"),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      _error(e.toString());
    }
  }

  void _error(String msg) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
  }

  // ── BUILD ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // Background image
          Positioned.fill(
            child: Image.asset(
              'assets/images/guardianpharmapills.jpg',
              fit: BoxFit.cover,
            ),
          ),
          // Dark overlay
          Positioned.fill(
            child: Container(color: const Color.fromRGBO(0, 0, 0, 0.25)),
          ),
          Center(
            child: SingleChildScrollView(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: Container(
                    width: 350,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 32,
                    ),
                    decoration: BoxDecoration(
                      color: const Color.fromRGBO(0, 0, 0, 0.35),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: const Color.fromRGBO(255, 255, 255, 0.15),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Pharmacy icon
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color.fromRGBO(255, 255, 255, 0.08),
                            border: Border.all(
                              color: const Color.fromRGBO(255, 255, 255, 0.12),
                            ),
                          ),
                          child: const Icon(
                            Icons.local_pharmacy_rounded,
                            color: Colors.blueAccent,
                            size: 42,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          "Welcome Back",
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 26),

                        // EMAIL
                        _input(emailController, "Email", Icons.email_outlined),
                        const SizedBox(height: 12),

                        // PASSWORD with show/hide toggle
                        TextField(
                          controller: passwordController,
                          obscureText: !_passwordVisible,
                          style: const TextStyle(color: Colors.white),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(
                              Icons.lock_outline,
                              color: Colors.white70,
                            ),
                            hintText: "Password (min 8 characters)",
                            hintStyle: const TextStyle(color: Colors.white38),
                            filled: true,
                            fillColor: const Color.fromRGBO(
                              255,
                              255,
                              255,
                              0.08,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _passwordVisible
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                                color: Colors.white54,
                                size: 20,
                              ),
                              onPressed: () => setState(
                                () => _passwordVisible = !_passwordVisible,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // ROLE DROPDOWN
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color.fromRGBO(255, 255, 255, 0.08),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: DropdownButton<String>(
                            value: selectedRole,
                            dropdownColor: Colors.black,
                            underline: const SizedBox(),
                            isExpanded: true,
                            style: const TextStyle(color: Colors.white),
                            items: const [
                              DropdownMenuItem(
                                value: "pharmacist",
                                child: Text("Pharmacist"),
                              ),
                              DropdownMenuItem(
                                value: "regulatory",
                                child: Text("Regulatory Authority"),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() {
                                selectedRole = value!;
                                licenseController.clear();
                              });
                            },
                          ),
                        ),
                        const SizedBox(height: 12),

                        // LICENSE FIELD — only for regulatory role
                        if (selectedRole == "regulatory") ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color.fromRGBO(255, 152, 0, 0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color.fromRGBO(255, 152, 0, 0.4),
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  color: Colors.orange,
                                  size: 14,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'License Number is required for Regulatory Authority login',
                                    style: TextStyle(
                                      color: Colors.orange,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          _input(
                            licenseController,
                            "License Number (16 digits)",
                            Icons.badge_outlined,
                            keyboardType: TextInputType.number,
                            maxLength: 16,
                          ),
                          const Padding(
                            padding: EdgeInsets.only(top: 4, left: 4),
                            child: Text(
                              "Must be exactly 16 numeric digits",
                              style: TextStyle(
                                color: Colors.white38,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // REMEMBER ME + FORGOT PASSWORD
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Checkbox(
                                  value: rememberMe,
                                  onChanged: (v) =>
                                      setState(() => rememberMe = v!),
                                  activeColor: Colors.blueAccent,
                                ),
                                const Text(
                                  "Remember me",
                                  style: TextStyle(color: Colors.white60),
                                ),
                              ],
                            ),
                            TextButton(
                              onPressed: forgotPassword,
                              child: const Text(
                                "Forgot Password?",
                                style: TextStyle(color: Colors.blueAccent),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // LOGIN BUTTON
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blueAccent,
                            ),
                            onPressed: loading ? null : login,
                            child: loading
                                ? const CircularProgressIndicator(
                                    color: Colors.white,
                                  )
                                : const Text(
                                    "Log In",
                                    style: TextStyle(color: Colors.white),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // SIGN UP LINK
                        GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SignupPage(),
                              ),
                            );
                          },
                          child: const Text(
                            "Don't have an account? Sign Up",
                            style: TextStyle(color: Colors.blueAccent),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String hint,
    IconData icon, {
    bool isPass = false,
    TextInputType? keyboardType,
    int? maxLength,
  }) {
    return TextField(
      controller: controller,
      obscureText: isPass,
      keyboardType: keyboardType,
      maxLength: maxLength,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        prefixIcon: Icon(icon, color: Colors.white70),
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38),
        filled: true,
        fillColor: const Color.fromRGBO(255, 255, 255, 0.08),
        counterStyle: const TextStyle(color: Colors.white38),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
