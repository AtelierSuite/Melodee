import SwiftUI

struct FBNavigationFileRow: View {

    @State var file: FSFile
    var layout: FileBrowserLayout = .list
    var path: ViewPath

    var body: some View {
        NavigationLink(value: path) {
            FBFileLabel(file: file, layout: layout)
        }
        .navigationLinkIndicatorVisibility(.hidden)
    }
}
