/// Central place for build-time feature flags.
///
/// Set with --dart-define=FLAG_NAME=true/false when running/building.
library;

/// Disable Firebase phone verification flows (OTP) in the client.
/// When true, sign-up and password reset will not invoke verifyPhoneNumber.
const bool kDisablePhoneVerification = bool.fromEnvironment(
  'DISABLE_PHONE_VERIFICATION',
  defaultValue: true,
);

/// Force Drive Mode to start automatically when the driver UI loads.
/// Useful for demos/tests where you want heartbeat/location without tapping.
const bool kForceDriveModeOnStart = bool.fromEnvironment(
  'FORCE_DRIVE_MODE_ON_START',
  defaultValue: false,
);

/// Show a demo map pin if the driver has no live/location data yet.
/// Useful for demos so the relative always sees a map.
const bool kShowDemoMapWhenNoData = bool.fromEnvironment(
  'SHOW_DEMO_MAP_WHEN_NO_DATA',
  defaultValue: false,
);
