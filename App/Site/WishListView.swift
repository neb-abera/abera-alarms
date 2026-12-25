import AberaCore
import SwiftUI

/// Neb's wish list: what is still wanted, best first. Read-only.
struct WishListView: View {
    @Bindable var model: SiteModel

    var body: some View {
        NavigationStack {
            List {
                if let error = model.wishListError {
                    if model.wishList.isEmpty {
                        // Build 56 showed "Nothing wanted" when the load failed.
                        ContentUnavailableView {
                            Label("Not loaded", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(error).accessibilityIdentifier("wishlist-error")
                        } actions: {
                            Button("Try again") { Task { await model.loadWishList() } }
                                .accessibilityIdentifier("wishlist-retry")
                        }
                    } else {
                        Text(error).foregroundStyle(.red).accessibilityIdentifier("wishlist-error")
                    }
                } else if !model.wishListLoaded {
                    ContentUnavailableView("Loading", systemImage: "gift")
                } else if model.wishList.isEmpty {
                    ContentUnavailableView("Nothing wanted right now", systemImage: "gift")
                }
                ForEach(model.wishList) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.item).font(.headline)
                        if let pick = item.pick { Text(pick).font(.subheadline) }
                        HStack(spacing: 8) {
                            if let price = item.price {
                                Text(price, format: .currency(code: "USD").precision(.fractionLength(0)))
                            }
                            if let window = item.buyWindow { Text(window) }
                            if let deadline = item.deadline, !AberaCore.DayText.isPast(deadline) {
                                Text("by \(AberaCore.DayText.display(deadline))")
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        if let deadline = item.deadline, AberaCore.DayText.isPast(deadline) {
                            Label(
                                "Deadline passed \(AberaCore.DayText.display(deadline))",
                                systemImage: "exclamationmark.circle.fill"
                            )
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("deadline-passed")
                        }
                        if let link = item.link, let url = URL(string: link) {
                            Link("Where to buy", destination: url).font(.footnote)
                        }
                    }
                    .accessibilityIdentifier("wish-\(item.item)")
                }
            }
            .navigationTitle("Wish list")
            .refreshable { await model.loadWishList() }
        }
    }
}
