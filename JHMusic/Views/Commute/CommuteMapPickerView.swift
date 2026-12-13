import SwiftUI
import MapKit
import CoreLocation

struct CommuteMapPickerView: View {
    let initialCoordinate: CLLocationCoordinate2D
    let alertRadiusMeters: Double
    let onSelectDestination: (CommuteDestination) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: MapCameraPosition
    @State private var pinCoordinate: CLLocationCoordinate2D
    @State private var resolvedName: String = "Pinned Stop"
    @State private var resolvedSubtitle: String = ""
    @State private var isGeocoding = false

    init(
        initialCoordinate: CLLocationCoordinate2D,
        alertRadiusMeters: Double,
        onSelectDestination: @escaping (CommuteDestination) -> Void
    ) {
        self.initialCoordinate = initialCoordinate
        self.alertRadiusMeters = alertRadiusMeters
        self.onSelectDestination = onSelectDestination
        _pinCoordinate = State(initialValue: initialCoordinate)
        _cameraPosition = State(initialValue: .region(
            MKCoordinateRegion(
                center: initialCoordinate,
                latitudinalMeters: max(alertRadiusMeters * 6, 1800),
                longitudinalMeters: max(alertRadiusMeters * 6, 1800)
            )
        ))
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    Annotation(resolvedName, coordinate: pinCoordinate) {
                        ZStack {
                            Circle()
                                .fill(JHColors.accent)
                                .frame(width: 28, height: 28)
                                .shadow(radius: 6)
                            Image(systemName: "tram.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                        }
                    }
                    MapCircle(center: pinCoordinate, radius: alertRadiusMeters)
                        .stroke(Color.green.opacity(0.8), lineWidth: 2)
                        .foregroundStyle(Color.green.opacity(0.18))
                }
                .mapStyle(.standard(elevation: .realistic))
                .onMapCameraChange(frequency: .onEnd) { context in
                    pinCoordinate = context.region.center
                    reverseGeocode(coordinate: context.region.center)
                }
                .ignoresSafeArea(edges: .bottom)

                // Center Crosshair Indicator
                Image(systemName: "plus")
                    .font(.title2.weight(.light))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)

                // Bottom Confirm Card
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isGeocoding ? "Locating stop..." : resolvedName)
                                .font(.headline)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(resolvedSubtitle.isEmpty
                                 ? String(format: "%.5f, %.5f", pinCoordinate.latitude, pinCoordinate.longitude)
                                 : resolvedSubtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                                .lineLimit(1)
                        }
                        Spacer()
                    }

                    Button {
                        Haptics.success()
                        let dest = CommuteDestination(
                            id: "map_\(pinCoordinate.latitude)_\(pinCoordinate.longitude)",
                            name: resolvedName,
                            subtitle: resolvedSubtitle.isEmpty
                                ? String(format: "%.5f, %.5f", pinCoordinate.latitude, pinCoordinate.longitude)
                                : resolvedSubtitle,
                            latitude: pinCoordinate.latitude,
                            longitude: pinCoordinate.longitude
                        )
                        onSelectDestination(dest)
                        dismiss()
                    } label: {
                        Text("Use This Stop (Alert Radius: \(Int(alertRadiusMeters))m)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .jhSurface(cornerRadius: 22, style: .liquidGlass, padding: 16)
                .padding(16)
            }
            .navigationTitle("Pick Stop on Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                reverseGeocode(coordinate: pinCoordinate)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func reverseGeocode(coordinate: CLLocationCoordinate2D) {
        isGeocoding = true
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        CLGeocoder().reverseGeocodeLocation(location) { placemarks, _ in
            Task { @MainActor in
                isGeocoding = false
                if let pm = placemarks?.first {
                    resolvedName = pm.name ?? pm.thoroughfare ?? pm.locality ?? "Pinned Stop"
                    resolvedSubtitle = [pm.thoroughfare, pm.locality, pm.administrativeArea]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty && $0 != resolvedName }
                        .joined(separator: ", ")
                } else {
                    resolvedName = "Pinned Stop"
                    resolvedSubtitle = String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
                }
            }
        }
    }
}
