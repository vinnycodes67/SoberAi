import Foundation

// DesignKit colour values as raw hex, for the shield extension which cannot
// link SwiftUI DesignKit. The shield is always dark, so these are the dark
// side of each `DSPalette` pair, and a unit test pins them to it so the block
// screen cannot drift from the app. All text is full ink, as in the app. No
// green: checked in is white.
enum CurfewShieldPalette {
  static let background: UInt32 = 0x0B0B0C
  static let textPrimary: UInt32 = 0xF5F4F1
  static let textSecondary: UInt32 = 0xF5F4F1
  static let accent: UInt32 = 0xFF6B1F
  static let onAccent: UInt32 = 0x0B0B0C
}
