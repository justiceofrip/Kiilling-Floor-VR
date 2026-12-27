// Authored tactical military MOLLE ammo pouch display & fallback magazine asset paths.
class KFVRAmmoSupplyProfile extends Object;
static function string NativeMeshPath() { return "KillingFloorStatics.L85Ammo"; }
static function string PouchMeshPath() { return "KFVRGameplay.KFVRAmmoPouch"; }
static function string PouchTexturePath() { return "KFVRGameplay.Pouch.KFVRAmmoPouchTex"; }
// Real-world NATO double-magazine MOLLE pouch proportion (~14cm W x 16.5cm H x 8cm D = ~0.22m sphere).
static function float DiameterMetres() { return 0.22; }
// Upright (+Z) with front MOLLE webbing & Fastex buckle facing outward (+X) and subtle +6.6 deg upward cant.
static function rotator LocalRotation() { return rot(1200,0,0); }
