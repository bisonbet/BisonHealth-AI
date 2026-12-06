import SwiftUI

struct ConnectionStatusBanner: View {
    let isOffline: Bool
    let requiresNetwork: Bool
    let onRetry: () -> Void
    
    var body: some View {
        HStack {
            Image(systemName: isOffline ? "wifi.slash" : "exclamationmark.triangle")
                .foregroundColor(.white)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(!requiresNetwork ? "On-Device AI Not Ready" : (isOffline ? "Offline" : "Connection Issue"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                
                Text(!requiresNetwork ? "Enable and download a chat model in Settings." : (isOffline ? "AI assistant unavailable" : "Check your AI server settings."))
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.8))
            }
            
            Spacer()
            
            Button("Retry") {
                onRetry()
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.white.opacity(0.2))
            .foregroundColor(.white)
            .cornerRadius(6)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(isOffline ? Color.red : Color.orange)
        .cornerRadius(8)
        .padding(.horizontal)
        .padding(.top, 4)
    }
}

#Preview {
    VStack {
        ConnectionStatusBanner(isOffline: true, requiresNetwork: true, onRetry: {})
        ConnectionStatusBanner(isOffline: false, requiresNetwork: false, onRetry: {})
    }
}