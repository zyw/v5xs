import XCTest
@testable import MonitorCore

final class DotfileKnowledgeBaseTests: XCTestCase {

    // MARK: - Coverage

    func testAtLeast50DotfilesCovered() {
        let count = DotfileKnowledgeBase.exactMatches.count
        XCTAssertGreaterThanOrEqual(count, 50, "知识库应至少覆盖 50 种 dotfile，当前 \(count) 种")
    }

    // MARK: - Categorize

    func testCategorizeExactMatch() {
        let url = URL(fileURLWithPath: "/Users/me/.zshrc")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".zshrc", path: url), .shellConfig)
    }

    func testCategorizeSSHIsSecurityKeys() {
        let url = URL(fileURLWithPath: "/Users/me/.ssh")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".ssh", path: url), .securityKeys)
    }

    func testCategorizeNpmIsPackageCache() {
        let url = URL(fileURLWithPath: "/Users/me/.npm")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".npm", path: url), .packageCache)
    }

    func testCategorizeDockerIsContainerVM() {
        let url = URL(fileURLWithPath: "/Users/me/.docker")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".docker", path: url), .containerVM)
    }

    func testCategorizeVscodeIsIDEEditor() {
        let url = URL(fileURLWithPath: "/Users/me/.vscode")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".vscode", path: url), .ideEditor)
    }

    func testCategorizeDropboxIsCloudSync() {
        let url = URL(fileURLWithPath: "/Users/me/.dropbox")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".dropbox", path: url), .cloudSync)
    }

    func testCategorizeConfigIsXDGDirs() {
        let url = URL(fileURLWithPath: "/Users/me/.config")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".config", path: url), .xdgDirs)
    }

    func testCategorizeUnknownFallsBackToOther() {
        let url = URL(fileURLWithPath: "/Users/me/.some-random-file")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".some-random-file", path: url), .other)
    }

    func testCategorizePrefixMatchSublimeText() {
        let url = URL(fileURLWithPath: "/Users/me/.sublime-text-5")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".sublime-text-5", path: url), .ideEditor)
    }

    func testCategorizePrefixMatchOhMyZsh() {
        let url = URL(fileURLWithPath: "/Users/me/.oh-my-zsh-custom")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".oh-my-zsh-custom", path: url), .shellConfig)
    }

    func testCategorizeCaseInsensitive() {
        let url = URL(fileURLWithPath: "/Users/me/.DS_Store")
        XCTAssertEqual(DotfileKnowledgeBase.categorize(name: ".DS_Store", path: url), .other)
    }

    // MARK: - Risk Level

    func testRiskLevelSafeForCacheFiles() {
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".npm", category: .packageCache), .safe)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".DS_Store", category: .other), .safe)
    }

    func testRiskLevelCautionForShellConfig() {
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".zshrc", category: .shellConfig), .caution)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".bash_profile", category: .shellConfig), .caution)
    }

    func testRiskLevelDangerousForSecurityKeys() {
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".ssh", category: .securityKeys), .dangerous)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".gnupg", category: .securityKeys), .dangerous)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".aws", category: .securityKeys), .dangerous)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".kube", category: .securityKeys), .dangerous)
    }

    func testRiskLevelProtectedForSystemFiles() {
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".Trash", category: .other), .protected)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".CFUserTextEncoding", category: .other), .protected)
        XCTAssertEqual(DotfileKnowledgeBase.riskLevel(for: ".vol", category: .other), .protected)
    }

    // MARK: - Protected

    func testIsProtectedTrueForSystemFiles() {
        XCTAssertTrue(DotfileKnowledgeBase.isProtected(".Trash"))
        XCTAssertTrue(DotfileKnowledgeBase.isProtected(".CFUserTextEncoding"))
        XCTAssertTrue(DotfileKnowledgeBase.isProtected(".vol"))
    }

    func testIsProtectedFalseForNormalFiles() {
        XCTAssertFalse(DotfileKnowledgeBase.isProtected(".zshrc"))
        XCTAssertFalse(DotfileKnowledgeBase.isProtected(".npm"))
        XCTAssertFalse(DotfileKnowledgeBase.isProtected(".ssh"))
    }

    func testIsProtectedCaseInsensitive() {
        XCTAssertTrue(DotfileKnowledgeBase.isProtected(".trash"))
        XCTAssertTrue(DotfileKnowledgeBase.isProtected(".TRASH"))
    }

    // MARK: - Safe to Clean

    func testSafeToCleanForCacheFiles() {
        XCTAssertTrue(DotfileKnowledgeBase.isSafeToClean(name: ".npm", category: .packageCache))
        XCTAssertTrue(DotfileKnowledgeBase.isSafeToClean(name: ".yarn", category: .packageCache))
        XCTAssertTrue(DotfileKnowledgeBase.isSafeToClean(name: ".DS_Store", category: .other))
        XCTAssertTrue(DotfileKnowledgeBase.isSafeToClean(name: ".cache", category: .xdgDirs))
        XCTAssertTrue(DotfileKnowledgeBase.isSafeToClean(name: ".gradle", category: .devTools))
        XCTAssertTrue(DotfileKnowledgeBase.isSafeToClean(name: ".m2", category: .devTools))
    }

    func testNotSafeToCleanForCriticalFiles() {
        XCTAssertFalse(DotfileKnowledgeBase.isSafeToClean(name: ".ssh", category: .securityKeys))
        XCTAssertFalse(DotfileKnowledgeBase.isSafeToClean(name: ".zshrc", category: .shellConfig))
        XCTAssertFalse(DotfileKnowledgeBase.isSafeToClean(name: ".gitconfig", category: .devTools))
    }

    func testNotSafeToCleanForProtectedFiles() {
        XCTAssertFalse(DotfileKnowledgeBase.isSafeToClean(name: ".Trash", category: .other))
        XCTAssertFalse(DotfileKnowledgeBase.isSafeToClean(name: ".CFUserTextEncoding", category: .other))
    }

    // MARK: - Notes (三语)

    func testNotesReturnNonEmptyForKnownFiles() {
        for lang in AppLanguage.allCases {
            let note = DotfileKnowledgeBase.note(for: ".zshrc", language: lang)
            XCTAssertFalse(note.isEmpty, "\(lang) 的 .zshrc 备注不应为空")
        }
    }

    func testNotesThreeLanguagesAllPresent() {
        let knownFiles = [".zshrc", ".ssh", ".npm", ".docker", ".DS_Store", ".gitconfig", ".pyenv", ".cache"]
        for file in knownFiles {
            for lang in AppLanguage.allCases {
                let note = DotfileKnowledgeBase.note(for: file, language: lang)
                XCTAssertFalse(note.isEmpty, "\(lang) 的 \(file) 备注不应为空")
            }
        }
    }

    func testNotesReturnsEmptyForUnknownFiles() {
        let note = DotfileKnowledgeBase.note(for: ".totally-unknown-file", language: .en)
        XCTAssertTrue(note.isEmpty)
    }

    func testNotesContentDiffersByLanguage() {
        let hans = DotfileKnowledgeBase.note(for: ".zshrc", language: .zhHans)
        let hant = DotfileKnowledgeBase.note(for: ".zshrc", language: .zhHant)
        let en = DotfileKnowledgeBase.note(for: ".zshrc", language: .en)
        // 三种语言的文案应该不完全相同（至少英文和中文不同）
        XCTAssertNotEqual(hans, en, "简中和英文文案应不同")
        XCTAssertNotEqual(hant, en, "繁中和英文文案应不同")
    }

    // MARK: - Delete Warnings

    func testDeleteWarningsForDangerousFiles() {
        for lang in AppLanguage.allCases {
            let warnings = DotfileKnowledgeBase.deleteWarnings(for: ".ssh", language: lang)
            XCTAssertGreaterThanOrEqual(warnings.count, 2, ".ssh 在 \(lang) 下应有至少 2 条警告")
        }
    }

    func testDeleteWarningsForCautionFiles() {
        for lang in AppLanguage.allCases {
            let warnings = DotfileKnowledgeBase.deleteWarnings(for: ".zshrc", language: lang)
            XCTAssertGreaterThanOrEqual(warnings.count, 2, ".zshrc 在 \(lang) 下应有至少 2 条警告")
        }
    }

    func testDeleteWarningsEmptyForSafeFiles() {
        let warnings = DotfileKnowledgeBase.deleteWarnings(for: ".npm", language: .en)
        XCTAssertTrue(warnings.isEmpty, "安全文件不应有删除警告")
    }

    func testDeleteWarningsEmptyForUnknownFiles() {
        let warnings = DotfileKnowledgeBase.deleteWarnings(for: ".unknown-file", language: .en)
        XCTAssertTrue(warnings.isEmpty)
    }

    // MARK: - Category Name

    func testCategoryNamesAreLocalized() {
        for category in DotfileCategory.allCases {
            for lang in AppLanguage.allCases {
                let name = DotfileKnowledgeBase.categoryName(for: category, language: lang)
                XCTAssertFalse(name.isEmpty, "\(category) 在 \(lang) 下的名称不应为空")
            }
        }
    }

    // MARK: - DotfileCategory Properties

    func testAllCategoriesHaveIcons() {
        for category in DotfileCategory.allCases {
            XCTAssertFalse(category.icon.isEmpty, "\(category) 应有图标")
        }
    }

    func testAllCategoriesHaveNameKeys() {
        for category in DotfileCategory.allCases {
            // nameKey 应能取到非空文案
            let name = Strings.text(category.nameKey, .en)
            XCTAssertFalse(name.isEmpty, "\(category).nameKey 在英文下应有文案")
        }
    }
}
