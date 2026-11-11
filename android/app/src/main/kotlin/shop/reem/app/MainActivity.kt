package shop.reem.app

import io.flutter.embedding.android.FlutterFragmentActivity

// A FragmentActivity because `local_auth` (the app lock) draws the system
// biometric prompt as a fragment; a plain FlutterActivity cannot host it and
// the prompt fails with "no_fragment_activity".
class MainActivity : FlutterFragmentActivity()
