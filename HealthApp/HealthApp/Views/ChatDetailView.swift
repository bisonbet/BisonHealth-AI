import SwiftUI
import Textual
import UIKit

struct ChatDetailView: View {
    @ObservedObject var chatManager: AIChatManager
    @State private var messageText: String = ""
    @Binding var showingContextSelector: Bool
    let isIPad: Bool
    
    @State private var showingConversationSettings = false
    @State private var showingExportOptions = false
    @State private var showingClearConfirmation = false
    @State private var showingDoctorSelector = false
    @State private var showingAIDocumentSelector = false
    @State private var errorMessage: String?
    @State private var alertTitle: String = "Error"
    @State private var showingErrorAlert = false
    @ObservedObject private var chatSettingsManager = SettingsManager.shared
    /// Mirrors `CloudProcessingConsent` so the view redraws when it changes. The policy
    /// itself lives in `CloudProcessingConsent` and is enforced by the send paths — this
    /// screen is one caller of it, not its owner.
    @AppStorage("hasAcknowledgedCloudProcessing") private var hasAcknowledgedCloudProcessing = false
    @State private var pendingCloudMessage: String?
    @FocusState private var isMessageInputFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            if let conversation = chatManager.currentConversation {
                conversationContentView(conversation: conversation)
            } else {
                emptyStateView
            }
        }
        .onTapGesture {
            // Dismiss keyboard when tapping outside the input field
            isMessageInputFocused = false
        }
        .background {
            if chatManager.currentConversation != nil {
                conversationShortcuts
            }
        }
        .navigationTitle(chatManager.currentConversation?.title ?? "BisonHealth AI")
        .navigationBarTitleDisplayMode(isIPad ? .inline : .large)
        .toolbar {
            if chatManager.currentConversation != nil {
                OverflowToolbarMenu {
                    menuContent
                }
            }
        }
        .sheet(isPresented: $showingConversationSettings) {
            ConversationSettingsView(
                conversation: chatManager.currentConversation,
                chatManager: chatManager,
                onSave: { updatedConversation in
                    // Conversation is already updated by chatManager
                }
            )
        }
        .sheet(isPresented: $showingExportOptions) {
            ConversationExportView(
                conversation: chatManager.currentConversation
            )
        }
        .sheet(isPresented: $showingDoctorSelector) {
            DoctorSelectorView(
                selectedDoctor: $chatManager.selectedDoctor,
                onSave: { doctor in
                    chatManager.selectDoctor(doctor)
                }
            )
        }
        .sheet(isPresented: $showingAIDocumentSelector) {
            UnifiedContextSelectorView(chatManager: chatManager)
                .presentationDetents([.large])
        }
        .confirmationDialog("Clear Messages", isPresented: $showingClearConfirmation) {
            Button("Clear All Messages", role: .destructive) {
                clearConversation()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will permanently delete all messages in this conversation. This action cannot be undone.")
        }
        .onAppear {
            if isIPad {
                // Auto-focus message input on iPad
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    isMessageInputFocused = true
                }
            }
        }
        .confirmationDialog(
            "Send to \(chatSettingsManager.modelPreferences.aiProvider.displayName)?",
            isPresented: Binding(
                get: { pendingCloudMessage != nil },
                set: { if !$0 { pendingCloudMessage = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Send and don't ask again") {
                CloudProcessingConsent.acknowledge()
                if let message = pendingCloudMessage { deliver(message) }
                pendingCloudMessage = nil
            }
            Button("Cancel", role: .cancel) { pendingCloudMessage = nil }
        } message: {
            Text("Your message and the health data you selected as context will be sent to this provider over the internet. Switch to the on-device model in Settings to keep everything on this device.")
        }
        .alert(alertTitle, isPresented: $showingErrorAlert) {
            Button("OK", role: .cancel) {
                errorMessage = nil
            }
        } message: {
            if let error = errorMessage {
                Text(error)
            }
        }
        // Note: iPad keyboard shortcuts would be implemented using
        // toolbar buttons with .keyboardShortcut modifiers
    }
    
    // MARK: - View Components
    
    @ViewBuilder
    private func conversationContentView(conversation: ChatConversation) -> some View {
        // Connection status indicator
        if !chatManager.isConnected {
            ConnectionStatusBanner(
                isOffline: chatManager.isBlockedByNetwork,
                requiresNetwork: chatManager.currentProviderRequiresNetwork,
                onRetry: {
                    Task {
                        await chatManager.checkConnection()
                    }
                }
            )
        }
        
        // Context indicator for iPad
        if isIPad && !conversation.includedHealthDataTypes.isEmpty {
            ContextIndicatorView(
                includedTypes: conversation.includedHealthDataTypes,
                onEditContext: {
                    showingContextSelector = true
                }
            )
        }
        
        // Messages list with iPad optimizations
        EnhancedMessageListView(
            messages: conversation.messages,
            isLoading: chatManager.isLoading,
            isIPad: isIPad,
            chatManager: chatManager,
            conversationId: conversation.id
        )
        
        // Keyboard accessory to dismiss keyboard
        if isMessageInputFocused {
            keyboardAccessoryView
        }
        
        // Says whether this message leaves the device, right above where it is typed
        processingLocationBadge

        // Message input with keyboard shortcuts
        messageInputView

        // Visible for the whole conversation, not only on the empty state (WS-13-09)
        AIDisclaimerFooter()
    }
    
    private var emptyStateView: some View {
        ChatEmptyStateView(
            onStartNewChat: {
                Task {
                    do {
                        _ = try await chatManager.startNewConversation()
                    } catch {
                        ErrorHandler.shared.handle(
                            error,
                            context: "Starting a new conversation",
                            severity: .error
                        )
                    }
                }
            }
        )
    }
    
    private var keyboardAccessoryView: some View {
        HStack {
            Button(action: {
                showingContextSelector = true
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "heart.text.square")
                    Text("Health Data")
                }
            }
            .font(.caption)
            .foregroundColor(BisonTheme.goldText)

            Button(action: {
                showingDoctorSelector = true
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "stethoscope")
                    Text("Doctor")
                }
            }
            .font(.caption)
            .foregroundColor(BisonTheme.goldText)
            .padding(.leading, 8)
            
            Spacer()
            
            Button(action: {
                isMessageInputFocused = false
            }) {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .background(Color(.systemGray6))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
    
    /// Says, in the place the user is actually looking, whether this message stays on the
    /// device or goes to a third party. The app's core claim is that health data stays
    /// local, and nothing in the chat UI distinguished the two — a user who had configured
    /// a cloud provider had no way to tell from this screen.
    private var processingLocationBadge: some View {
        let goesToCloud = chatManager.currentProviderRequiresNetwork
        return Label(
            goesToCloud
                ? "Sent to \(chatSettingsManager.modelPreferences.aiProvider.displayName)"
                : "Stays on this device",
            systemImage: goesToCloud ? "cloud" : "lock.iphone"
        )
        .font(.caption2)
        .foregroundStyle(goesToCloud ? .orange : .secondary)
        .padding(.horizontal, 16)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("processingLocationBadge")
    }

    private var messageInputView: some View {
        EnhancedMessageInputView(
            text: $messageText,
            isEnabled: chatManager.isConnected
                && !chatManager.isBlockedByNetwork
                && !chatManager.isLoading
                && !chatManager.isSendingMessage,
            isIPad: isIPad,
            onSend: {
                sendMessage()
            },
            onContextTap: {
                showingContextSelector = true
            }
        )
        .focused($isMessageInputFocused)
    }
    
    private func sendMessage() {
        let message = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }

        guard !chatManager.isLoading && !chatManager.isSendingMessage else {
            alertTitle = "Please Wait"
            errorMessage = AIChatError.messageInFlight.localizedDescription
            showingErrorAlert = true
            return
        }

        // Nothing previously told the user that configuring a cloud provider means their
        // health context is sent to a third party. Ask once, before the first such send.
        if CloudProcessingConsent.isRequired(for: chatManager.currentProvider) {
            pendingCloudMessage = message
            return
        }

        deliver(message)
    }

    private func deliver(_ message: String) {

        Task {
            do {
                // Use streaming by default for better user experience
                try await chatManager.sendMessage(message, useStreaming: !AppTestRuntime.isUITesting)
                await MainActor.run {
                    messageText = ""
                    if isIPad {
                        isMessageInputFocused = true
                    } else {
                        // On iPhone, dismiss keyboard after sending to show tab bar
                        isMessageInputFocused = false
                    }
                }
            } catch {
                if let chatError = error as? AIChatError, case .messageInFlight = chatError {
                    alertTitle = "Please Wait"
                    errorMessage = chatError.localizedDescription
                } else {
                    alertTitle = "Error"
                    errorMessage = "Failed to send message: \(error.localizedDescription)"
                }
                showingErrorAlert = true
            }
        }
    }
    
    private func clearConversation() {
        guard let conversation = chatManager.currentConversation else { return }
        
        Task {
            do {
                try await chatManager.clearConversationMessages(conversation)
            } catch {
                errorMessage = "Failed to clear conversation: \(error.localizedDescription)"
                showingErrorAlert = true
            }
        }
    }
    
    /// The overflow menu's keyboard shortcuts. SwiftUI only registers a shortcut on a menu
    /// item while the menu is open, so on iPad these never fired from a hardware keyboard.
    /// Invisible buttons in the view's background are always registered; the menu items
    /// keep showing the shortcut so it stays discoverable.
    private var conversationShortcuts: some View {
        ZStack {
            Button("Conversation Settings") { showingConversationSettings = true }
                .keyboardShortcut(",", modifiers: [.command])
            Button("Health Data") { showingAIDocumentSelector = true }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Button("Export Conversation") { showingExportOptions = true }
                .keyboardShortcut("e", modifiers: [.command])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var menuContent: some View {
        Button("Conversation Settings", systemImage: "gear") {
            showingConversationSettings = true
        }
        .keyboardShortcut(",", modifiers: [.command])

        Button("Health Data", systemImage: "heart.text.square") {
            showingAIDocumentSelector = true
        }
        .keyboardShortcut("h", modifiers: [.command, .shift])

        Divider()

        Button("Export Conversation", systemImage: "square.and.arrow.up") {
            showingExportOptions = true
        }
        .keyboardShortcut("e", modifiers: [.command])

        Button("Clear Messages", systemImage: "trash", role: .destructive) {
            showingClearConfirmation = true
        }
    }
}

struct ContextIndicatorView: View {
    let includedTypes: Set<HealthDataType>
    let onEditContext: () -> Void

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: "heart.text.square")
                    .font(.caption)
                    .foregroundColor(BisonTheme.goldText)

                Text("Sharing:")
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack(spacing: 4) {
                    ForEach(Array(includedTypes).prefix(4), id: \.self) { dataType in
                        Text(dataType.shortName)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(BisonTheme.gold.opacity(0.1))
                            .foregroundColor(BisonTheme.goldText)
                            .cornerRadius(4)
                    }

                    if includedTypes.count > 4 {
                        Text("+\(includedTypes.count - 4)")
                            .font(.caption2)
                            .foregroundColor(BisonTheme.goldText)
                    }
                }
            }

            Spacer()

            Button("Edit") {
                onEditContext()
            }
            .font(.caption)
            .foregroundColor(BisonTheme.goldText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemGray6))
    }
}

struct EnhancedMessageListView: View {
    let messages: [ChatMessage]
    let isLoading: Bool
    let isIPad: Bool
    var chatManager: AIChatManager?
    var conversationId: UUID?

    // Compute filtered messages once instead of on every render
    private var visibleMessages: [ChatMessage] {
        messages.filter { !$0.content.isEmpty }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: isIPad ? 16 : 12) {
                    ForEach(visibleMessages) { message in
                        EnhancedMessageBubbleView(
                            message: message,
                            isIPad: isIPad,
                            chatManager: chatManager,
                            conversationId: conversationId
                        )
                        .equatable()
                        .id(message.id)
                    }

                    if isLoading {
                        TypingIndicatorView()
                            .accessibilityIdentifier("typingIndicator")
                            .id("typing")
                    }
                }
                .padding(.horizontal, isIPad ? 24 : 16)
                .padding(.vertical, 8)
            }
            .onChange(of: messages.last?.id) {
                // Only scroll when a NEW message is actually added (not when existing messages update)
                // This prevents unnecessary scrolling and animations during message updates
                withAnimation(.easeOut(duration: 0.2)) {
                    if let lastMessage = messages.last {
                        proxy.scrollTo(lastMessage.id, anchor: .bottom)
                    }
                }
            }
            .onChange(of: isLoading) {
                if isLoading {
                    // No animation when loading indicator appears - just show it
                    proxy.scrollTo("typing", anchor: .bottom)
                }
            }
        }
    }
}

struct TypingIndicatorView: View {
    @State private var isAnimating = false
    /// The dots pulse forever otherwise; with Reduce Motion on they stay still (WS-10-12).
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "brain.head.profile")
                        .foregroundColor(.green)
                        .font(.caption)

                    Text("BisonHealth AI")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 4) {
                    ForEach(0..<3) { index in
                        Circle()
                            .fill(Color.secondary)
                            .frame(width: 8, height: 8)
                            .scaleEffect(isAnimating ? 1.2 : 0.8)
                            .animation(
                                Animation.easeInOut(duration: 0.6)
                                    .repeatForever()
                                    .delay(Double(index) * 0.2),
                                value: isAnimating
                            )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.systemGray6))
                .cornerRadius(18)
            }

            Spacer(minLength: 50)
        }
        .onAppear {
            isAnimating = !reduceMotion
        }
        .onDisappear {
            isAnimating = false
        }
    }
}

struct EnhancedMessageBubbleView: View, Equatable {
    let message: ChatMessage
    let isIPad: Bool
    var chatManager: AIChatManager?
    var conversationId: UUID?

    @State private var showingCopyConfirmation = false
    @State private var isRetrying = false

    // MARK: - Equatable
    /// Custom Equatable implementation to prevent unnecessary re-renders during streaming
    /// - Only re-renders if message content, status, or error state changes
    /// - Excludes timestamp and metadata to prevent re-renders on every state update
    /// - Critical for performance: prevents full view rebuild for each streamed character
    /// `nonisolated` because `Equatable` is not main-actor isolated while `View`
    /// conformance isolates this type. Every property read below is a `Sendable`
    /// stored property, which SE-0434 makes implicitly `nonisolated`.
    nonisolated static func == (lhs: EnhancedMessageBubbleView, rhs: EnhancedMessageBubbleView) -> Bool {
        lhs.message.id == rhs.message.id &&
        lhs.message.content == rhs.message.content &&
        lhs.message.status == rhs.message.status &&
        lhs.message.isError == rhs.message.isError &&
        lhs.message.lastError == rhs.message.lastError &&
        lhs.isIPad == rhs.isIPad &&
        lhs.conversationId == rhs.conversationId &&
        lhs.chatManager === rhs.chatManager  // Compare by reference identity
    }

    private var markdownContentView: some View {
        buildMarkdownView()
    }

    private var messageBackground: Color {
        if message.status == .failed || message.isError {
            return Color.red.opacity(0.8)
        } else if message.status == .retrying {
            return Color.orange
        } else if message.status == .sending {
            return BisonTheme.gold.opacity(0.7)
        }
        return BisonTheme.gold
    }

    /// Text colour that actually reads against `messageBackground`.
    ///
    /// White on `BisonTheme.gold` measures 2.91:1 in light mode and **1.89:1 in dark** —
    /// failing WCAG AA (4.5:1) and failing even the large-text threshold (3:1). This is the
    /// surface where someone reads their own messages back. `BisonTheme.inkOnGold` already
    /// existed and gives 5.83:1 and 8.97:1.
    ///
    /// Red keeps white, which is the conventional pairing. The `.retrying` orange was not
    /// measured and is left alone deliberately rather than changed on a guess.
    private var messageForeground: Color {
        if message.status == .failed || message.isError {
            return .white
        } else if message.status == .retrying {
            return .white
        }
        return BisonTheme.inkOnGold
    }

    private func statusColor(for status: MessageStatus) -> Color {
        switch status {
        case .sent: return .green
        case .pending: return .gray
        case .sending: return BisonTheme.gold
        case .failed: return .red
        case .retrying: return .orange
        }
    }

    private func retryMessage() {
        guard let chatManager = chatManager,
              let conversationId = conversationId else {
            return
        }

        isRetrying = true

        Task {
            await chatManager.retryFailedMessage(message, conversationId: conversationId)
            isRetrying = false
        }
    }
    
    private func buildMarkdownView() -> some View {
        // This runs on every render of the bubble, and the content arriving here has already
        // been cleaned by whichever provider produced it — `cleanConversational` does
        // everything `clean` does. Re-cleaning cost about 15 ms per pass on a 30K-character
        // answer, on the main thread, while a reply was streaming in every 50 ms.
        //
        // Not removed outright, because this call is also what stops the markdown renderer
        // fetching a model-emitted image URL. `needsCleaning` is a few substring checks over
        // already-clean text and only pays for a pass when one is actually needed.
        let cleanedContent = AIResponseCleaner.needsCleaning(message.content)
            ? AIResponseCleaner.clean(message.content)
            : message.content

        return StructuredText(markdown: cleanedContent)
            .textual.structuredTextStyle(.gitHub)
            .textual.textSelection(.enabled)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.systemGray6))
            .cornerRadius(18)
    }
    
    var body: some View {
        HStack {
            if message.isFromUser {
                Spacer(minLength: isIPad ? 100 : 50)

                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 8) {
                        // Show retry button for failed messages
                        if message.canRetry && !isRetrying {
                            Button {
                                retryMessage()
                            } label: {
                                Label("Retry", systemImage: "arrow.clockwise")
                                    .font(.caption)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.orange)
                                    .cornerRadius(12)
                            }
                        }

                        // Show status indicator
                        if let status = message.status {
                            Image(systemName: status.icon)
                                .font(.caption2)
                                .foregroundColor(statusColor(for: status))
                        }

                        Text(message.content)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(messageBackground)
                            .foregroundColor(messageForeground)
                            .cornerRadius(18)
                            .textSelection(.enabled) // Enable text selection on iPad
                    }

                    // Show error message if failed
                    if let lastError = message.lastError {
                        Text(lastError)
                            .font(.caption2)
                            .foregroundColor(.red)
                            .padding(.horizontal, 4)
                    }

                    HStack(spacing: 4) {
                        if message.retryCount > 0 {
                            Text("Retried \(message.retryCount)x")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }

                        Text(message.formattedTimestamp)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "brain.head.profile")
                            .foregroundColor(message.isError ? .red : .green)
                            .font(.caption)
                        
                        Text(message.role.displayName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    // Use Textual for assistant messages (which contain markdown from AI doctor)
                    // Keep plain Text for user messages
                    if message.isError {
                        Text(message.content)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Color.red.opacity(0.1))
                            .foregroundColor(.red)
                            .cornerRadius(18)
                            .textSelection(.enabled)
                    } else {
                        markdownContentView
                    }
                    
                    HStack(spacing: 8) {
                        Text(message.formattedTimestamp)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        
                        if let tokens = message.tokens {
                            Text("• \(tokens) tokens")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        if let processingTime = message.processingTime {
                            Text("• \(String(format: "%.1f", processingTime))s")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                Spacer(minLength: isIPad ? 100 : 50)
            }
        }
        .contextMenu {
            Button("Copy Message", systemImage: "doc.on.doc") {
                PrivatePasteboard.copy(message.content)
                showingCopyConfirmation = true
            }
            
            if !message.isFromUser {
                Button("Copy Response", systemImage: "doc.on.doc.fill") {
                    PrivatePasteboard.copy(message.content)
                    showingCopyConfirmation = true
                }
            }
        }
        .alert("Copied", isPresented: $showingCopyConfirmation) {
            Button("OK") { }
        } message: {
            Text("Message copied to clipboard")
        }
    }
}

struct EnhancedMessageInputView: View {
    @Binding var text: String
    let isEnabled: Bool
    let isIPad: Bool
    let onSend: () -> Void
    let onContextTap: () -> Void
    
    @FocusState private var isTextFieldFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            
            HStack(spacing: 12) {
                // Context button for iPad
                if isIPad {
                    Button(action: onContextTap) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.title3)
                            .foregroundColor(BisonTheme.goldText)
                    }
                    .buttonStyle(.borderless)
                }
                
                TextField("Type your message...", text: $text, axis: .vertical)
                    .textFieldStyle(PlainTextFieldStyle())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.systemGray6))
                    .cornerRadius(20)
                    .focused($isTextFieldFocused)
                    .disabled(!isEnabled)
                    .lineLimit(1...8)
                    .accessibilityIdentifier("chat.messageInput")
                    .onSubmit {
                        if isIPad {
                            // On iPad, Enter sends message, Shift+Enter adds new line
                            onSend()
                        }
                    }
                
                Button(action: {
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        onSend()
                        if isIPad {
                            // Keep focus on iPad for continuous typing
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                isTextFieldFocused = true
                            }
                        } else {
                            // On iPhone, dismiss keyboard after sending to show tab bar
                            isTextFieldFocused = false
                        }
                    }
                }) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundColor(canSend ? BisonTheme.goldText : .secondary)
                }
                .accessibilityIdentifier("chat.sendButton")
                .disabled(!canSend)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color(.systemBackground))
        }
    }
    
    private var canSend: Bool {
        isEnabled && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// Placeholder views for sheets
struct ConversationSettingsView: View {
    let conversation: ChatConversation?
    let chatManager: AIChatManager
    let onSave: (ChatConversation) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settingsManager = SettingsManager.shared
    @State private var useStreaming = true
    @State private var conversationTitle = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showingError = false
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Conversation") {
                    TextField("Title", text: $conversationTitle)
                        .onAppear {
                            conversationTitle = conversation?.title ?? ""
                        }
                }
                
                Section("AI Settings") {
                    Toggle("Streaming Responses", isOn: $useStreaming)
                    
                    HStack {
                        Text("Provider")
                        Spacer()
                        Text(settingsManager.modelPreferences.aiProvider.displayName)
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Text("Model")
                        Spacer()
                        Text(currentModelDisplayName)
                            .foregroundColor(.secondary)
                    }
                    
                    NavigationLink("Change Model") {
                        Text("To change the AI model, go to Settings > Models")
                            .navigationTitle("Model Selection")
                            .navigationBarTitleDisplayMode(.inline)
                    }
                }
                
                Section {
                    Text("Streaming responses provide real-time feedback as the AI generates text, creating a more interactive experience.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        saveConversationTitle()
                    }
                    .disabled(isSaving || conversationTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Error", isPresented: $showingError) {
                Button("OK", role: .cancel) { }
            } message: {
                if let error = errorMessage {
                    Text(error)
                }
            }
        }
    }
    
    private var currentModelDisplayName: String {
        let prefs = settingsManager.modelPreferences
        switch prefs.aiProvider {
        case .bedrock:
            return prefs.bedrockModel
        case .openAICompatible:
            return prefs.openAICompatibleModel.isEmpty ? "Not configured" : prefs.openAICompatibleModel
        case .onDeviceLLM:
            return MLXModelInfo.selectedModel.displayName
        }
    }
    
    private func saveConversationTitle() {
        guard let conversation = conversation else {
            dismiss()
            return
        }
        
        let trimmedTitle = conversationTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            errorMessage = "Title cannot be empty"
            showingError = true
            return
        }
        
        // If title hasn't changed, just dismiss
        if trimmedTitle == conversation.title {
            dismiss()
            return
        }
        
        isSaving = true
        
        Task {
            do {
                try await chatManager.updateConversationTitle(conversation, newTitle: trimmedTitle)
                await MainActor.run {
                    isSaving = false
                    onSave(conversation)
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    errorMessage = "Failed to update conversation title: \(error.localizedDescription)"
                    showingError = true
                }
            }
        }
    }
}

struct ConversationExportView: View {
    let conversation: ChatConversation?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var exporter = ConversationExporter(fileSystemManager: FileSystemManager.shared)

    @State private var selectedFormat: ExportFormat = .pdf
    @State private var isExporting = false
    @State private var exportedFileURL: URL?
    @State private var showingShareSheet = false
    @State private var errorMessage: String?
    @State private var showingError = false
    @State private var showingShareWarning = false

    enum ExportFormat: String, CaseIterable {
        case pdf = "PDF"
        case markdown = "Markdown"

        var displayName: String { rawValue }
        var icon: String {
            switch self {
            case .pdf: return "doc.fill"
            case .markdown: return "doc.text.fill"
            }
        }
        var description: String {
            switch self {
            case .pdf: return "Well-formatted PDF document"
            case .markdown: return "Plain text markdown format"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let conv = conversation {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(conv.title)
                                .font(.headline)
                            HStack {
                                Text("\(conv.messages.count) messages")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text("•")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(formatDate(conv.updatedAt))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Conversation")
                }

                Section {
                    ForEach(ExportFormat.allCases, id: \.self) { format in
                        HStack {
                            Image(systemName: format.icon)
                                .foregroundColor(BisonTheme.goldText)
                                .frame(width: 30)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(format.displayName)
                                    .font(.body)
                                Text(format.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            if selectedFormat == format {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(BisonTheme.goldText)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedFormat = format
                        }
                    }
                } header: {
                    Text("Export Format")
                }

                Section {
                    Button(action: { exportConversation() }) {
                        HStack {
                            Spacer()
                            if isExporting {
                                ProgressView()
                                    .padding(.trailing, 8)
                            }
                            Text(isExporting ? "Exporting..." : "Export Conversation")
                                .font(.headline)
                            Spacer()
                        }
                    }
                    .disabled(isExporting || conversation == nil)
                }

                if let error = errorMessage {
                    Section {
                        Text(error)
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
            }
            .navigationTitle("Export Conversation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingShareSheet) {
                if let url = exportedFileURL {
                    ShareSheet(items: [url])
                }
            }
            .alert("Export Error", isPresented: $showingError) {
                Button("OK", role: .cancel) {
                    errorMessage = nil
                }
            } message: {
                if let error = errorMessage {
                    Text(error)
                }
            }
            .alert("Share Health Information Warning", isPresented: $showingShareWarning) {
                Button("Cancel", role: .cancel) {
                    // Close export window after canceling share
                    dismiss()
                }
                Button("I Understand, Share") {
                    showingShareSheet = true
                }
            } message: {
                Text("You are about to share a file containing Protected Health Information.\n\nBe cautious when selecting where to share:\n\n• Avoid cloud services unless HIPAA-compliant\n• Don't share via unencrypted messaging\n• Only share with trusted recipients\n• Consider the security of the destination app\n• Remember that once shared, you cannot control the data")
            }
            .onChange(of: showingShareSheet) { oldValue, newValue in
                // Close export window when share sheet is dismissed (user finished sharing or cancelled)
                if oldValue && !newValue {
                    dismiss()
                }
            }
        }
    }

    private func exportConversation() {
        guard let conversation = conversation else {
            errorMessage = "No conversation to export"
            showingError = true
            return
        }

        isExporting = true
        errorMessage = nil

        Task {
            do {
                let exportURL: URL

                switch selectedFormat {
                case .pdf:
                    exportURL = try await exporter.exportConversationAsPDF(conversation)
                case .markdown:
                    exportURL = try await exporter.exportConversationAsMarkdown(conversation)
                }

                await MainActor.run {
                    exportedFileURL = exportURL
                    isExporting = false
                    showingShareWarning = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showingError = true
                    isExporting = false
                }
            }
        }
    }

    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

#Preview {
    ChatDetailView(
        chatManager: AIChatManager(
            healthDataManager: HealthDataManager.shared,
            databaseManager: DatabaseManager.shared
        ),
        showingContextSelector: .constant(false),
        isIPad: true
    )
}
