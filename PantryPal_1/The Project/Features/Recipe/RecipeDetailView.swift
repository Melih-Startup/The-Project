//
//  RecipeDetailView.swift
//  PantryPal · Features/Recipe
//

import SwiftUI

struct RecipeDetailView: View {
    let recipe: Recipe
    @EnvironmentObject private var env: AppEnvironment
    @State private var isSaved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PPTheme.Space.xl) {
                RecipeDetailContent(recipe: recipe)
            }
            .padding(PPTheme.Space.xl)
        }
        .background(PPTheme.Palette.charcoal)
        .scrollIndicators(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PPTheme.Palette.charcoal, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task {
                        if isSaved {
                            await env.libraryVM.delete(recipe)
                        } else {
                            try? await env.recipeRepo.save(recipe)
                            await env.libraryVM.load()
                        }
                        isSaved.toggle()
                    }
                } label: {
                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(PPTheme.Palette.gold)
                }
            }
        }
        .task {
            isSaved = env.libraryVM.saved.contains { $0.id == recipe.id }
        }
    }
}

/// Shared renderer for a recipe body — used inside the Instant Snack result
/// phase, plan day detail, and the saved-recipe screen.
struct RecipeDetailContent: View {
    let recipe: Recipe
    @EnvironmentObject private var env: AppEnvironment
    @State private var checkedSteps: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: PPTheme.Space.xl) {

            // Header
            VStack(alignment: .leading, spacing: PPTheme.Space.s) {
                HStack(spacing: 8) {
                    EyebrowLabel(text: recipe.cuisine)
                    if recipe.isAIGenerated {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10))
                            .foregroundStyle(PPTheme.Palette.gold)
                    }
                }
                Text(recipe.name)
                    .font(PPTheme.Typo.display(28))
                    .foregroundStyle(PPTheme.Palette.offWhite)
                    .fixedSize(horizontal: false, vertical: true)
                RecipeStatStrip(recipe: recipe)
            }

            // Stat tiles (serif numerals — signature element from the web design)
            HStack(spacing: PPTheme.Space.m) {
                statTile(value: "\(recipe.minutes)", label: "Minutes")
                statTile(value: "\(recipe.calories)", label: "Calories")
                statTile(value: "\(recipe.proteinGrams)g", label: "Protein")
                statTile(value: "\(recipe.servings)", label: "Serves")
            }

            // Ingredients — pantry-aware checkmarks
            VStack(alignment: .leading, spacing: PPTheme.Space.m) {
                EyebrowLabel(text: "Ingredients")
                PPCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { index, ingredient in
                            HStack(spacing: PPTheme.Space.m) {
                                Image(systemName: hasInPantry(ingredient) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 15))
                                    .foregroundStyle(hasInPantry(ingredient) ? PPTheme.Palette.gold : PPTheme.Palette.warmGray.opacity(0.5))
                                Text(ingredient)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(PPTheme.Palette.offWhite)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 9)
                            if index < recipe.ingredients.count - 1 {
                                Divider().overlay(PPTheme.Palette.hairline)
                            }
                        }
                    }
                }
            }

            // Steps — tappable cook-along checklist
            VStack(alignment: .leading, spacing: PPTheme.Space.m) {
                EyebrowLabel(text: "Method")
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                    Button {
                        withAnimation(.spring(duration: 0.2)) {
                            if checkedSteps.contains(index) { checkedSteps.remove(index) }
                            else { checkedSteps.insert(index) }
                        }
                    } label: {
                        HStack(alignment: .top, spacing: PPTheme.Space.l) {
                            Text("\(index + 1)")
                                .font(PPTheme.Typo.statNumeral(15))
                                .foregroundStyle(checkedSteps.contains(index) ? PPTheme.Palette.charcoal : PPTheme.Palette.gold)
                                .frame(width: 30, height: 30)
                                .background(
                                    checkedSteps.contains(index)
                                        ? AnyShapeStyle(PPTheme.Palette.goldGradient)
                                        : AnyShapeStyle(PPTheme.Palette.gold.opacity(0.12)),
                                    in: .circle
                                )
                            Text(step)
                                .font(.system(size: 14.5))
                                .lineSpacing(3)
                                .foregroundStyle(
                                    checkedSteps.contains(index)
                                        ? PPTheme.Palette.warmGray
                                        : PPTheme.Palette.offWhite
                                )
                                .strikethrough(checkedSteps.contains(index), color: PPTheme.Palette.warmGray)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func statTile(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(PPTheme.Typo.statNumeral(20))
                .foregroundStyle(PPTheme.Palette.gold)
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .kerning(1.2)
                .foregroundStyle(PPTheme.Palette.warmGray)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, PPTheme.Space.l)
        .background(PPTheme.Palette.surface, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(PPTheme.Palette.hairline, lineWidth: 1))
    }

    private func hasInPantry(_ ingredient: String) -> Bool {
        let key = ingredient.lowercased()
        return env.pantryVM.items.contains {
            key.contains($0.normalizedKey) || $0.normalizedKey.contains(key)
        }
    }
}
