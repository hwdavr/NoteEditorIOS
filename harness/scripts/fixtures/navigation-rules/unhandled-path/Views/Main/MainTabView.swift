struct MainTabView {
    @State private var path: [String] = []
    var body: some View {
        NavigationStack(path: $path) { homeView() }
    }
}
