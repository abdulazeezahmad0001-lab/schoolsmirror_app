import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api/api_client.dart';
import '../services/biometric_service.dart';
import '../services/app_flags.dart';
import 'sm_ui.dart';
import 'push_notification_service.dart';

/// Login: glass card over the slideshow, "welcome back" mode for returning users,
/// fingerprint button always shown on phones (turn it on after the first password login, or from the admin menu),
/// logo preloader while signing in.
///
/// Roles that share this screen: portaladmin, subadmin, teacher, student.
/// Only role == "student" goes to the student portal; everyone else goes to admin home.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _loginCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _passFocus = FocusNode();

  bool _loading = false;
  bool _bioLoading = false;
  BioSupport _bioSupport = BioSupport.unsupported;
  bool _bioEnrolled = false;
  bool _obscure = true;
  bool _useOther = false; // "Not you?"
  bool _hasSession = false; // a saved session exists on this phone (offline use)
  bool _networkDown = false;
  String? _error;
  String? _bioStatus;
  LastLogin _last = const LastLogin('', '', '');

  late final AnimationController _enterCtrl;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  bool get _returning => _last.exists && !_useOther;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _fade = CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(begin: const Offset(0, .08), end: Offset.zero).animate(CurvedAnimation(parent: _enterCtrl, curve: Curves.easeOutCubic));
    _enterCtrl.forward();
    _boot();
  }

  Future<void> _boot() async {
    var last = const LastLogin('', '', '');
    try {
      last = await AppFlags.lastLogin().timeout(const Duration(seconds: 6));
    } catch (_) {}
    var hasTok = false;
    try {
      await ApiClient.loadToken();
      hasTok = (ApiClient.token ?? '').isNotEmpty;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _last = last;
      _hasSession = hasTok;
      if (last.exists) _loginCtrl.text = last.id;
    });
    await _initBiometric();
  }

  Future<void> _initBiometric() async {
    try {
      final support = await BiometricService.support();
      final enrolled = support == BioSupport.ready && await BiometricService.isEnrolled();
      if (!mounted) return;
      setState(() {
        _bioSupport = support;
        _bioEnrolled = enrolled;
        if (enrolled) {
          _bioStatus = 'Fingerprint is ready';
        } else if (support == BioSupport.notEnrolledOnPhone) {
          _bioStatus = 'Add a fingerprint in your phone settings';
        } else if (support == BioSupport.unsupported) {
          _bioStatus = null;
        } else {
          _bioStatus = 'Fingerprint — turn it on after you sign in';
        }
      });
      // Auto-prompt only when enrolled AND we know this is a returning user
      if (enrolled && _returning) {
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted && !_loading && !_bioLoading) _biometricLogin();
      }
    } catch (_) {
      // biometrics are optional (web / unsupported phones)
    }
  }

  // ───────────────────────────── password login ─────────────────────────────
  Future<void> _passwordLogin() async {
    final login = _returning ? _last.id : _loginCtrl.text.trim();
    final pass = _passCtrl.text;
    if (login.isEmpty || pass.isEmpty) {
      setState(() => _error = _returning ? 'Please enter your password' : 'Please enter your email/ID and password');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
      _networkDown = false;
    });
    var navigated = false;
    try {
      final deviceId = await BiometricService.deviceId();
      final result = await ApiClient.login(login: login, password: pass, deviceId: deviceId);
      if (!mounted) return;
      if (result['success'] == true) {
        navigated = await _afterLogin(result, login, pass, viaBio: false);
      } else {
        final net = result['network_error'] == true;
        setState(() {
          _networkDown = net;
          _error = net ? ApiClient.noNetworkMessage : (result['message']?.toString() ?? 'Login failed');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _networkDown = true;
          _error = ApiClient.noNetworkMessage;
        });
      }
    } finally {
      if (mounted && !navigated) setState(() => _loading = false);
    }
  }

  /// Normalise role so portaladmin / subadmin / teacher never land on the student portal.
  static String _normaliseRole(String raw) {
    final r = raw.toLowerCase().trim();
    if (r == 'student') return 'student';
    if (r == 'portaladmin' || r == 'admin' || r == 'portal_admin') return 'portaladmin';
    if (r == 'subadmin' || r == 'sub_admin') return 'subadmin';
    if (r == 'teacher') return 'teacher';
    // Unknown → admin home (safer than student portal for staff accounts)
    return r.isEmpty ? '' : 'teacher';
  }

  /// remember the user, offer fingerprint, start push, open the right home. Returns true when it navigated.
  Future<bool> _afterLogin(Map<String, dynamic> result, String login, String pass, {required bool viaBio}) async {
    final data = result['data'] is Map ? Map<String, dynamic>.from(result['data']) : <String, dynamic>{};
    // Prefer nested data.role, fall back to top-level role some older endpoints send
    final roleRaw = '${data['role'] ?? result['role'] ?? ''}';
    final role = _normaliseRole(roleRaw);
    final name = '${data['fullname'] ?? data['name'] ?? data['username'] ?? data['schoolname'] ?? ''}'.trim();

    // never let phone storage hold up signing in: remember the user in the background
    unawaited(AppFlags.saveLastLogin(
      id: login,
      name: name.isNotEmpty ? name : (_last.id == login ? _last.name : ''),
      role: role,
    ).timeout(const Duration(seconds: 5), onTimeout: () {}).catchError((_) {}));

    // fingerprint sign-in: offered once, the Opay way (the phone's fingerprint prompt appears when you tap Enable)
    if (!viaBio && _bioSupport == BioSupport.ready && !_bioEnrolled && mounted) {
      var serverOn = false;
      try {
        serverOn = await ApiClient.biometricStatus(await BiometricService.deviceId());
      } catch (_) {}
      if (serverOn) {
        // the school server already has it ON for this phone (the phone only lost its copy): restore it quietly, no pop-up
        if (await BiometricService.enable(login)) {
          _bioEnrolled = true;
          if (mounted) setState(() => _bioStatus = 'Fingerprint is ready');
        }
      } else {
        var declined = false;
        try {
          declined = await AppFlags.bioPromptDeclined().timeout(const Duration(seconds: 3));
        } catch (_) {}
        if (!declined && mounted) {
          final yes = await smConfirm(
            context,
            'Use fingerprint next time?',
            'Sign in faster with your fingerprint. Your password is NOT saved on the phone — the school server checks it. You can switch this off any time in Settings → Security.',
            yes: 'Enable',
            no: 'Not now',
            icon: Icons.fingerprint_rounded,
          );
          if (yes == true && mounted) {
            final r = await BiometricService.enableWithFingerprint(login);
            if (r.ok) {
              _bioEnrolled = true;
              unawaited(AppFlags.setBioPromptDeclined(false).catchError((_) {}));
              if (mounted) {
                setState(() => _bioStatus = 'Fingerprint is ready');
                smToast(context, 'Fingerprint sign-in is on.');
              }
            } else if (mounted) {
              if (r.needsPhoneSetup) {
                await smAlert(context, 'No fingerprint on this phone', r.message, icon: Icons.fingerprint_rounded, color: SM.amber);
              } else {
                smToast(context, r.message, kind: SmKind.warn);
              }
            }
          } else if (yes == false) {
            unawaited(AppFlags.setBioPromptDeclined(true).catchError((_) {}));
          }
        }
      }
    }
    _startPush();
    if (!mounted) return false;
    _routeByRole(role.isNotEmpty ? role : _normaliseRole(_last.role));
    return true;
  }

  /// every role registers its phone for push notifications right after login
  Future<void> _startPush() async {
    try {
      await ApiClient.loadToken();
      final t = ApiClient.token;
      if (t != null && t.isNotEmpty) PushNotificationService.instance.start(authToken: t);
    } catch (_) {}
  }

  // ───────────────────────────── fingerprint login ─────────────────────────────
  Future<void> _biometricLogin() async {
    if (_bioSupport == BioSupport.unsupported) {
      smAlert(
        context,
        'Fingerprint is not available',
        'This phone does not support fingerprint sign-in. Please sign in with your password.',
        icon: Icons.fingerprint_rounded,
        color: SM.amber,
      );
      return;
    }
    if (_bioSupport == BioSupport.notEnrolledOnPhone) {
      smAlert(
        context,
        'No fingerprint on this phone',
        'Add a fingerprint (or face unlock) in your phone Settings → Security, then come back and sign in with your password once to turn fingerprint sign-in on in the app.',
        icon: Icons.fingerprint_rounded,
        color: SM.amber,
      );
      return;
    }
    if (!_bioEnrolled) {
      smAlert(
        context,
        'Turn on fingerprint sign-in',
        'Sign in with your password once and tap “Enable” when the app asks. You can switch it on or off any time in Settings → Security.',
        icon: Icons.fingerprint_rounded,
        color: SM.blueLight,
      );
      return;
    }
    setState(() {
      _bioLoading = true;
      _bioStatus = 'Verifying fingerprint…';
      _error = null;
    });
    var navigated = false;
    try {
      // 1) the phone checks the owner's fingerprint
      final scan = await BiometricService.authenticateDetailed(allowDeviceLock: true).timeout(const Duration(seconds: 60));
      if (scan != BioResult.success) {
        if (!mounted) return;
        switch (scan) {
          case BioResult.notEnrolled:
            setState(() => _bioStatus = null);
            smAlert(
              context,
              'No fingerprint on this phone',
              'Add a fingerprint in your phone Settings → Security, then try again. You can still sign in with your password.',
              icon: Icons.fingerprint_rounded,
              color: SM.amber,
            );
            break;
          case BioResult.notAvailable:
            setState(() => _bioStatus = 'Fingerprint is not available. Enter your password instead.');
            break;
          case BioResult.lockedOut:
            setState(() => _bioStatus = 'Too many tries. Wait a moment or enter your password.');
            break;
          case BioResult.error:
            setState(() => _bioStatus = 'Fingerprint unavailable. Enter your password instead.');
            break;
          default:
            setState(() => _bioStatus = 'Not recognised. Try again or enter your password.');
        }
        return;
      }
      // 2) the SERVER decides: users.biometric_enabled + this phone's token
      final creds = await BiometricService.retrieveCredentials();
      if (creds == null) {
        if (mounted) {
          setState(() {
            _bioEnrolled = false;
            _bioStatus = 'Fingerprint was reset. Sign in with your password once.';
          });
        }
        return;
      }
      final dev = await BiometricService.deviceId();
      final result = await ApiClient.biometricLogin(login: creds.login, bioToken: creds.token, deviceId: dev);
      if (!mounted) return;
      if (result['success'] == true) {
        navigated = await _afterLogin(result, creds.login, '', viaBio: true);
      } else if (result['network_error'] == true) {
        setState(() {
          _networkDown = true;
          _bioStatus = ApiClient.noNetworkMessage;
        });
      } else if ((result['data'] is Map) && (result['data'] as Map)['bio_expired'] == true) {
        // the server switched this phone off (or the school did): forget the token here too
        await BiometricService.wipeLocal();
        setState(() {
          _bioEnrolled = false;
          _bioStatus = null;
          _error = '${result['message'] ?? 'Fingerprint sign-in expired. Please sign in with your password.'}';
        });
      } else {
        setState(() {
          _bioStatus = null;
          _error = '${result['message'] ?? 'Could not sign in with fingerprint.'}';
        });
      }
    } on TimeoutException {
      if (mounted) setState(() => _bioStatus = 'Fingerprint is not responding. Enter your password instead.');
    } catch (_) {
      if (mounted) setState(() => _bioStatus = 'Fingerprint unavailable. Enter your password instead.');
    } finally {
      if (mounted && !navigated) setState(() => _bioLoading = false);
    }
  }

  void _routeByRole(String role) {
    // ONLY exact student → student portal. portaladmin / subadmin / teacher → admin home.
    final r = _normaliseRole(role);
    if (r == 'student') {
      Navigator.of(context).pushReplacementNamed('/student');
    } else {
      // portaladmin, subadmin, teacher, or unknown staff → admin
      Navigator.of(context).pushReplacementNamed('/admin');
    }
  }

  /// no internet but this phone still has a saved session: open the app and work offline
  void _continueOffline() {
    _routeByRole(_last.role);
  }

  Future<void> _notYou() async {
    await AppFlags.forgetLastLogin();
    if (!mounted) return;
    setState(() {
      _last = const LastLogin('', '', '');
      _useOther = false;
      _loginCtrl.clear();
      _passCtrl.clear();
      _error = null;
    });
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _loginCtrl.dispose();
    _passCtrl.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  // ───────────────────────────── UI ─────────────────────────────
  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light));
    return Scaffold(
      backgroundColor: SM.bg1,
      body: Stack(fit: StackFit.expand, children: [
        // slideshow background (unchanged)
        const SmKeepColors(child: _AnimatedLoginBackground()),
        Container(color: SM.a(SM.bg0, .52)),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [SM.a(SM.bg0, .15), SM.a(SM.bg0, .55)]),
          ),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: FadeTransition(
                opacity: _fade,
                child: SlideTransition(position: _slide, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 410), child: _glassCard())),
              ),
            ),
          ),
        ),
        SmBusyOverlay(show: _loading || _bioLoading, label: _bioLoading ? 'Verifying…' : 'Signing you in…'),
      ]),
    );
  }

  Widget _glassCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [SM.a(Colors.white, .20), SM.a(Colors.white, .09)]),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: SM.a(Colors.white, .32), width: 1.2),
            boxShadow: [BoxShadow(color: SM.a(Colors.black, .35), blurRadius: 44, offset: const Offset(0, 22))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _brand(),
            const SizedBox(height: 18),
            _returning ? _returningHeader() : _newHeader(),
            const SizedBox(height: 20),
            if (_error != null) ...[_errorBox(_error!), const SizedBox(height: 14)],
            if (_returning) _idChip() else ...[_label('Email or Student ID'), const SizedBox(height: 7), _idField(), const SizedBox(height: 14)],
            if (_returning) const SizedBox(height: 14),
            _label('Password'),
            const SizedBox(height: 7),
            _passField(),
            const SizedBox(height: 20),
            SmButton(label: _returning ? 'Continue' : 'Login', icon: Icons.arrow_forward_rounded, gradient: SM.hot, glow: SM.orange, height: 56, loading: _loading, onTap: _passwordLogin),
            if (!kIsWeb) ...[const SizedBox(height: 18), _fingerprint()],
            if (_returning) ...[
              const SizedBox(height: 14),
              Center(child: TextButton(onPressed: _notYou, child: const Text('Not you? Use another account', style: TextStyle(color: SM.muted, fontWeight: FontWeight.w600)))),
            ],
            if (_hasSession && (_networkDown || _returning)) ...[
              const SizedBox(height: 2),
              Center(
                child: TextButton.icon(
                  onPressed: _continueOffline,
                  icon: Icon(Icons.wifi_off_rounded, size: 17, color: _networkDown ? SM.amber : SM.faint),
                  label: Text('Open offline', style: TextStyle(color: _networkDown ? SM.amber : SM.faint, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _brand() => Center(
        child: Container(
          width: 84,
          height: 84,
          padding: const EdgeInsets.all(3.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const SweepGradient(colors: [Color(0xFFF7941D), Color(0xFFFF4D8D), Color(0xFF6C8CE0), Color(0xFF22D3EE), Color(0xFFF7941D)]),
            boxShadow: [BoxShadow(color: SM.a(SM.orange, .35), blurRadius: 26)],
          ),
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: ClipOval(child: const SmLogoImage()),
          ),
        ),
      );

  Widget _newHeader() => const Column(children: [
        Text('Welcome to SchoolsMirror', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -.4)),
        SizedBox(height: 6),
        Text('Sign in with your email or student ID', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFDDE6F7), fontSize: 14)),
      ]);

  Widget _returningHeader() => Column(children: [
        const Text('Welcome back 👋', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800, letterSpacing: -.4)),
        if (_last.name.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(_last.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
        ],
        const SizedBox(height: 6),
        const Text('Just enter your password to continue', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFDDE6F7), fontSize: 14)),
      ]);

  Widget _idChip() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(color: SM.a(Colors.white, .14), borderRadius: BorderRadius.circular(18), border: Border.all(color: SM.a(Colors.white, .28))),
        child: Row(children: [
          Container(width: 36, height: 36, decoration: BoxDecoration(gradient: SM.brand, borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.badge_rounded, color: Colors.white, size: 19)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Your ID / email', style: TextStyle(color: Color(0xFFDDE6F7), fontSize: 11.5)),
              Text(_last.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: .4)),
            ]),
          ),
          const Icon(Icons.verified_rounded, color: SM.green, size: 22),
        ]),
      );

  Widget _label(String t) => Text(t, style: const TextStyle(color: Color(0xFFE8EEFB), fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: .4));

  InputDecoration _dec(String hint, IconData icon, {Widget? suffix}) =>
      smInput(hint, icon: icon, suffix: suffix, accent: SM.orange).copyWith(fillColor: SM.a(Colors.white, .15));

  Widget _idField() => TextField(
        controller: _loginCtrl,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.next,
        style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600),
        cursorColor: SM.orange,
        decoration: _dec('Enter email or student ID', Icons.person_outline_rounded),
        onSubmitted: (_) => _passFocus.requestFocus(),
      );

  Widget _passField() => TextField(
        controller: _passCtrl,
        focusNode: _passFocus,
        obscureText: _obscure,
        textInputAction: TextInputAction.done,
        style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600),
        cursorColor: SM.orange,
        decoration: _dec(
          'Enter your password',
          Icons.lock_outline_rounded,
          suffix: IconButton(
            icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: SM.muted, size: 21),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        onSubmitted: (_) => _passwordLogin(),
      );

  Widget _errorBox(String msg) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: SM.a(SM.rose, .16), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(SM.rose, .55))),
        child: Row(children: [
          const Icon(Icons.error_outline_rounded, color: SM.rose, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(msg, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600))),
        ]),
      );

  Widget _fingerprint() => Column(children: [
        Row(children: [
          Expanded(child: Container(height: 1, color: SM.a(Colors.white, .22))),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: TextStyle(color: Color(0xFFDDE6F7), fontSize: 12))),
          Expanded(child: Container(height: 1, color: SM.a(Colors.white, .22))),
        ]),
        const SizedBox(height: 10),
        SmPress(
          onTap: _bioLoading ? null : _biometricLogin,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SM.brand,
              boxShadow: [BoxShadow(color: SM.a(SM.blueLight, .4), blurRadius: 14)],
              border: Border.all(color: SM.a(Colors.white, .35), width: 1.2),
            ),
            child: const Icon(Icons.fingerprint_rounded, color: Colors.white, size: 26),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _bioStatus ??
              (_bioEnrolled
                  ? 'Use fingerprint'
                  : (_bioSupport == BioSupport.notEnrolledOnPhone
                      ? 'Add a fingerprint in your phone settings'
                      : 'Fingerprint — turn it on after you sign in')),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFFE8EEFB), fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
      ]);
}

/// Auto-changing background with 2 images.
class _AnimatedLoginBackground extends StatefulWidget {
  const _AnimatedLoginBackground();

  @override
  State<_AnimatedLoginBackground> createState() => _AnimatedLoginBackgroundState();
}

class _AnimatedLoginBackgroundState extends State<_AnimatedLoginBackground> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  Timer? _timer;

  final List<String> _images = [
    'assets/images/login_bg.jpg',
    'assets/images/image.jpg',
  ];

  @override
  void initState() {
    super.initState();
    _startSlideshow();
  }

  void _startSlideshow() {
    _timer = Timer.periodic(const Duration(seconds: 6), (Timer timer) {
      if (_currentPage < _images.length - 1) {
        _currentPage++;
      } else {
        _currentPage = 0;
      }
      if (_pageController.hasClients) {
        _pageController.animateToPage(
          _currentPage,
          duration: const Duration(milliseconds: 1500),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _pageController,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _images.length,
      itemBuilder: (context, index) {
        return AnimatedScale(
          scale: 1.05,
          duration: const Duration(seconds: 6),
          child: Image.asset(
            _images[index],
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0A1929), Color(0xFF132F4C), Color(0xFF0A1929)],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
