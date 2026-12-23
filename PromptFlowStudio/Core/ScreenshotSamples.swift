#if DEBUG
import Foundation
import SwiftData
import SwiftUI

/// Sample content for App Store screenshots. Debug builds only: set the ScreenshotSamples default
/// (or launch with -ScreenshotSamples YES), and optionally ScreenshotVideo to a video path for a take to caption.
enum ScreenshotSamples {
    static var isRequested: Bool { UserDefaults.standard.bool(forKey: "ScreenshotSamples") }

    @MainActor static func container() throws -> ModelContainer {
        let container = try StudioPersistence.inMemory()
        let context = container.mainContext
        let youtube = StudioFolder(name: "YouTube"), course = StudioFolder(name: "Course"), shorts = StudioFolder(name: "Short Videos")
        [youtube, course, shorts].forEach(context.insert)
        let samples: [(String, String, StudioFolder?, Bool)] = [
            ("Product Launch", launchScript, youtube, true),
            ("Lesson 3: Lighting Basics", "## Welcome back\nToday we are setting up soft, flattering light with one lamp and a white wall.\n\n## Key light\nPlace the light slightly above your eye line, about forty-five degrees to one side.\n\n## Fill\nBounce some light back with a white card to soften the shadows.", course, false),
            ("Three Tips for Better Reels", "Hook them in the first second. Say the promise out loud. Then show it, do not just tell it.", shorts, true),
            ("Weekly Channel Update", "Hi everyone, here is what is new on the channel this week, and what is coming next.", youtube, false),
            ("Conference Talk", "Good morning. I want to start with a question: when did you last read a script and still sound like yourself?", nil, false),
        ]
        var launch: StudioProject?
        for (index, sample) in samples.enumerated() {
            let script = StudioScript(title: "Main Script", body: sample.1)
            let project = StudioProject(title: sample.0, modifiedAt: Date.now.addingTimeInterval(Double(-index) * 5_400), isFavorite: sample.3, scripts: [script])
            project.selectedScriptID = script.id; project.folder = sample.2
            context.insert(project)
            if index == 0 { launch = project }
        }
        if let launch, let script = launch.selectedScript {
            if let path = UserDefaults.standard.string(forKey: "ScreenshotVideo") {
                let duration = 24.0
                let take = RecordingSession(projectID: launch.id, scriptID: script.id, videoReference: path, duration: duration, scriptSnapshot: script.body)
                let timed = ScriptCaptionTimingService().makeCaptions(script: script.body, duration: duration, events: [])
                if !UserDefaults.standard.bool(forKey: "ScreenshotNoCaptions") { take.captionTrack = CaptionTrack(source: .prompterScript, document: CaptionSegmentationService().segment(document: timed, settings: CaptionSegmentationSettings(), source: .prompterScript)) }
                // As after a real recording, when the sample starts without captions.
                if take.captionTrack == nil, UserDefaults.standard.bool(forKey: "ScreenshotTakeReview") { take.captionTrack = TakeCaptionMaker.captions(for: take) }
                context.insert(take)
            }
        }
        try context.save()
        return container
    }

    private static let launchScript = """
    Hi, I'm so glad you're here. Today I want to show you something we have been building for a long time.
    Recording yourself should feel easy. You should be able to look into the lens, read every word, and still sound natural.
    That is why we made SelfiePrompt. Your script scrolls right under the camera, at your pace, while you record.
    When you are done, your captions are already timed to what you said.
    """
}

/// Opens the screen shown after a recording on the sample take, for screenshots: launch with -ScreenshotTakeReview YES.
struct ScreenshotTakeReview: ViewModifier {
    @Query(sort: \RecordingSession.createdAt, order: .reverse) private var sessions: [RecordingSession]
    @State private var showing = UserDefaults.standard.bool(forKey: "ScreenshotTakeReview")
    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(isPresented: Binding(get: { showing && sessions.first?.videoURL != nil }, set: { showing = $0 })) {
            if let take = sessions.first, let url = take.videoURL { TakeReviewView(session: take, url: url, done: { showing = false }, editCaptions: { showing = false }).environment(\.colorScheme, .dark) }
        }
        #else
        content
        #endif
    }
}
#endif
