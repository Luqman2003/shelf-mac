import SwiftUI

// Every full-screen cover in the app goes up through here. Now and then
// SwiftUI builds a cover without the environment of the page under it, and
// a view that reads a store from there ends the app. So the stores are
// handed to the cover itself.

extension View {
    func cover<Cover: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Cover
    ) -> some View {
        modifier(PresentedCover(isPresented: isPresented, onDismiss: onDismiss, cover: content))
    }

    func cover<Item: Identifiable, Cover: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Cover
    ) -> some View {
        modifier(ItemCover(item: item, onDismiss: onDismiss, cover: content))
    }
}

private struct PresentedCover<Cover: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: (() -> Void)?
    let cover: () -> Cover
    let stores = Stores()

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented, onDismiss: onDismiss) {
            stores.given(to: cover())
        }
    }
}

private struct ItemCover<Item: Identifiable, Cover: View>: ViewModifier {
    @Binding var item: Item?
    let onDismiss: (() -> Void)?
    let cover: (Item) -> Cover
    let stores = Stores()

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $item, onDismiss: onDismiss) {
            stores.given(to: cover($0))
        }
    }
}

/// What the app keeps for all its screens, as the page has it.
private struct Stores: DynamicProperty {
    @Environment(LibraryStore.self) private var library: LibraryStore?
    @Environment(ClubStore.self) private var clubs: ClubStore?
    @Environment(Follows.self) private var follows: Follows?
    @Environment(ProfileBackup.self) private var backup: ProfileBackup?
    @Environment(ActivityStore.self) private var activity: ActivityStore?
    @Environment(PlaceSync.self) private var places: PlaceSync?

    func given(to cover: some View) -> some View {
        cover
            .environment(library)
            .environment(clubs)
            .environment(follows)
            .environment(backup)
            .environment(activity)
            .environment(places)
    }
}
