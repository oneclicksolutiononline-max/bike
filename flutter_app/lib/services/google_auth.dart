import 'package:google_sign_in/google_sign_in.dart';

/// Who the sign-in is made out to. The server can name another one.
String googleClientId =
    '875352201962-6331t7euqu410tc3fng3fsa5jb43ra5u.apps.googleusercontent.com';

/// Asks the phone for a Google account and returns its signed proof, or null
/// when the person closed the chooser. Throws when Google could not answer.
Future<String?> Function() googleIdToken = _ask;

Future<String?> _ask() async {
  try {
    await GoogleSignIn.instance.initialize(serverClientId: googleClientId);
    final a = await GoogleSignIn.instance.authenticate();
    return a.authentication.idToken;
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) return null;
    rethrow;
  }
}
