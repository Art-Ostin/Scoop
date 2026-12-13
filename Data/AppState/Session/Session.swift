//
//  Session.swift
//  Scoop
//
//  Created by Art Ostin on 16/08/2025.
//

import Foundation
import SwiftUI
import Network

enum ShowProfilesState {
    case active, closed, respond
}

@MainActor
//Holds all the stream Tasks so they can be cancelled later
final class TaskBag {
    private var tasks: [String: Task<Void, Never>] = [:]
    func insert(_ key: String, _ task: Task<Void, Never>) {
        tasks[key]?.cancel()
        tasks[key] = task
    }
    func cancel(_ key: String) {
        tasks.removeValue(forKey: key)?.cancel()
    }
    func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
    }
}

@MainActor
@Observable class Session {

    //Injected
    let authService: AuthServicing
    let defaultsManager: DefaultsManaging
    let userRepo: UserRepository
    let eventsRepo: EventsRepository
    let profilesRepo: ProfilesRepository
    let chatRepo: ChatRepository
    let profileLoader: ProfileLoading
    let imageLoader: ImageLoading
    let notifications: InAppNotificationCenter

    //Firestore queues an offline write silently and never returns, so a save asks this first
    @ObservationIgnored private let network: NWPathMonitor = { let monitor = NWPathMonitor(); monitor.start(queue: .global(qos: .utility)); return monitor }()
    var isOnline: Bool { network.currentPath.status == .satisfied }

    //Listeners the app holds — cancelled when the session stops
    private let streams = TaskBag()
    private var authStreamTask: Task<Void, Never>?

    //Session state
    var appState: AppState = .booting
    private(set) var sessionUser: UserProfile?
    //The user the last session ran with. SwiftUI re-runs a dying subtree's builders inside the very
    //transaction that stopSession() nils `sessionUser` — a fullScreenCover rebuilds its ViewModel
    //there — so `user` has to still answer for that final frame. Observation-ignored on purpose:
    //it is teardown ballast, never something a view should re-render on.
    @ObservationIgnored private var lastSessionUser: UserProfile?
    var profilesHaveLoaded: Bool = false
    
    var profiles: [PendingProfile] = []
    // TODO: load from the profile and save back. Until then the Availability marks live here, for this run of the app only:
    // one copy, so Edit Profile and Meet show the same days
    var availability: [Date: DayAvailability] = [:]
    var declinedProfiles: [DeclinedProfile] = []
    var declinedEvents: [EventProfile] = []

    private(set) var sentInvites: [EventProfile] = []
    private(set) var invites: [EventProfile] = []
    private(set) var events: [EventProfile] = []
    private(set) var pastEvents: [EventProfile] = []
    
    
    
    //The chat currently on screen, so its banners are suppressed
    var activeChatEventId: String?

    var user: UserProfile {
        guard let user = sessionUser ?? lastSessionUser else { fatalError("Session not started") }
        return user
    }

    init(
        authService: AuthServicing,
        defaultsManager: DefaultsManaging,
        userRepo: UserRepository,
        eventsRepo: EventsRepository,
        profilesRepo: ProfilesRepository,
        chatRepo: ChatRepository,
        profileLoader: ProfileLoading,
        imageLoader: ImageLoading,
        notifications: InAppNotificationCenter)
    {
        self.authService = authService
        self.defaultsManager = defaultsManager
        self.userRepo = userRepo
        self.eventsRepo = eventsRepo
        self.profilesRepo = profilesRepo
        self.chatRepo = chatRepo
        self.profileLoader = profileLoader
        self.imageLoader = imageLoader
        self.notifications = notifications
    }
}

extension Session {

    func setSessionUser(_ user: UserProfile?) {
        if let user { lastSessionUser = user }
        sessionUser = user
    }

    func setAuthStream(_ task: Task<Void, Never>?) {
        authStreamTask?.cancel()
        authStreamTask = task
    }

    func cancelAllStreams() {
        streams.cancelAll()
    }
    
    func subscribeImageLoad(for user: UserProfile) {
        streams.insert("profileImages", Task { @MainActor [weak self] in
            _ = await self?.imageLoader.loadProfileImages(user)
        })
    }
    
    //Starter switch, to load the declined profiles when app opens (in the background)
    func subscribeDeclinedLoad() {
        streams.insert("declinedProfiles", Task { @MainActor [weak self] in
            await self?.loadRecentlyDeclined()
        })
        streams.insert("declinedEvents", Task { @MainActor [weak self] in
            await self?.loadRecentlyDeclinedEvents()
        })
    }
}

extension Session {

    func setInitialEvents(sent: [EventProfile], invites: [EventProfile], active: [EventProfile], past: [EventProfile]) {
        self.sentInvites = sent
        self.invites = invites
        self.events = active
        self.pastEvents = past
    }

    func appendInvites(_ profiles: [EventProfile]) {
        invites.append(contentsOf: profiles)
    }

    func removeInvite(id: String) {
        invites.removeAll { $0.event.id == id }
    }

    func acceptInvite(eventId: String) {
        guard let i = invites.firstIndex(where: { $0.event.id == eventId }) else { return }
        events.append(invites.remove(at: i))
    }

    //The sender's half of acceptInvite: an invite we sent lives in sentInvites and has never been
    //in invites, so the bucket it crosses out of when they accept is a different one
    func acceptSentInvite(eventId: String) {
        guard let i = sentInvites.firstIndex(where: { $0.event.id == eventId }) else { return }
        events.append(sentInvites.remove(at: i))
    }

    func archiveEvent(eventId: String) {
        guard let i = events.firstIndex(where: { $0.event.id == eventId }) else { return }
        pastEvents.append(events.remove(at: i))
    }

    func removeEvent(id: String) {
        invites.removeAll { $0.event.id == id }
        events.removeAll { $0.event.id == id }
        pastEvents.removeAll { $0.event.id == id }
    }
    
    func updateEvent(_ event: UserEvent) {
        if let i = events.firstIndex(where: { $0.event.id == event.id }) {
            events[i].event = event
        } else if let i = pastEvents.firstIndex(where: { $0.event.id == event.id }) {
            pastEvents[i].event = event
        } else if let i = invites.firstIndex(where: { $0.event.id == event.id }) {
            invites[i].event = event
        }
    }
    
    //Logic for adding and removing 'sent' Invites
    func appendSentInvites(_ profiles: [EventProfile]) {
        sentInvites.append(contentsOf: profiles)
    }
    
    func removeSentInvite(id: String) {
        sentInvites.removeAll { $0.id == id }
    }
}
 
//Logic dealing with the popups in the app shown to the User (Probably remove later ad have notification section)
extension Session {
    
    func recentChatStream() {
        subscribe("recentChat", to: eventsRepo.eventMessageTracker(userId: user.id)) { [weak self] change in
            switch change {
            case .added(let popup), .modified(let popup):
                self?.presentPopup(popup)
            case .initial, .removed:
                break
            }
        }
    }

    private func presentPopup(_ popup: MessagePopup) {
        guard popup.eventId != activeChatEventId else { return }
        notifications.push(.newMessage(popup))
    }
    
    //Creates a Reusable Sequence throughout the session Manager
    func subscribe<S: AsyncSequence>(
        _ key: String,
        to stream: S,
        handler: @escaping (S.Element) async throws -> Void
    ) {
        streams.insert(key, Task { @MainActor in
            do {
                for try await element in stream {
                    try await handler(element)
                }
            } catch {
                print(error)
            }
        })
    }
}

//Logic dealing with loading recently declined events

extension Session {
    //Upon launch load the invites the user declined in the last 3 days
    func loadRecentlyDeclinedEvents() async {
        let since = Date.now.addingTimeInterval(-UserEvent.declinedWindow)
        //Stamp who this load is for, so a sign-out mid-flight can't land these in the next account
        let loadingFor = user.id
        
        do {
            let declined = try await eventsRepo.recentlyDeclined(userId: loadingFor, since: since)
            let loaded = try await profileLoader.fromEvents(declined)
            guard sessionUser?.id == loadingFor else { return }
            mergeDeclinedEvents(loaded)
        } catch {
            print ("Error")
        }
    }

    //The fetch runs as a launch task, so an invite declined locally while it was in flight has to survive it.
    //The server's copy wins where both have the invite. fromEvents returns in finish order, so restore newest first
    private func mergeDeclinedEvents(_ fetched: [EventProfile]) {
        let fetchedIds = Set(fetched.map(\.id))
        let localOnly = declinedEvents.filter { !fetchedIds.contains($0.id) }
        declinedEvents = (fetched + localOnly).sorted { ($0.event.declinedAt ?? .distantPast) > ($1.event.declinedAt ?? .distantPast) }
    }

    //Locally add a just-declined invite, so History shows it without a relaunch. The caller hands the invite in
    //because the events listener prunes it from `invites` the moment the decline lands locally, before the write returns
    func declineInvite(_ invite: EventProfile) {
        var declined = invite
        declined.event.status = .declined
        declined.event.declinedAt = .now
        //Replace rather than skip: the launch load can land the same invite first, and one id must mean one card
        declinedEvents.removeAll { $0.id == invite.id }
        declinedEvents.insert(declined, at: 0)
    }
}


