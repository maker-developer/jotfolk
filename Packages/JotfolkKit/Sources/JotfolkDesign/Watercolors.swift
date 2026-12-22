import SwiftUI

/// The app's watercolors in a circle: sky through lavender, rose, sand and sage, and back to sky
/// so the seam doesn't show. Soft, never loud.
public enum Watercolors {
    public static let ring: [Color] = [
        Color(red: 0.40, green: 0.57, blue: 0.82),  // sky
        Color(red: 0.58, green: 0.50, blue: 0.80),  // lavender
        Color(red: 0.86, green: 0.52, blue: 0.60),  // rose
        Color(red: 0.90, green: 0.68, blue: 0.42),  // sand
        Color(red: 0.45, green: 0.70, blue: 0.56),  // sage
        Color(red: 0.40, green: 0.57, blue: 0.82),  // sky again
    ]
}
