import SwiftUI

struct InspectorSidebarView: View {
    @ObservedObject var viewModel: GraphViewModel
    var isFloating: Bool = false
    var floatingWidth: CGFloat? = nil
    var onClose: (() -> Void)? = nil

    @State private var newMetaKey: String = ""
    @State private var newMetaValue: String = ""
    @State private var previewPicture: NodePicture? = nil

    var body: some View {
        Group {
            if let node = viewModel.selectedNode {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerSection(for: node)
                        Divider()

                        if node.type == .folder {
                            picturesSection(for: node, isFolder: true)
                            Divider()
                        } else if node.type == .group {
                            groupMembersSection(for: node)
                            Divider()
                            picturesSection(for: node, isFolder: false)
                            Divider()
                        } else {
                            picturesSection(for: node, isFolder: false)
                            Divider()
                            combineIntoGroupBar(for: node)
                        }

                        quickAttachSection(for: node)
                        Divider()
                        identitySection(for: node)
                        Divider()
                        geolocationSection(for: node)
                        Divider()
                        metadataSection(for: node)
                        Divider()
                        notesSection(for: node)
                        Divider()
                        connectionsSection(for: node)
                    }
                    .padding(16)
                }
                .sheet(item: $previewPicture) { pic in
                    PicturePreviewSheet(
                        picture: pic,
                        node: node,
                        viewModel: viewModel,
                        onClose: { previewPicture = nil }
                    )
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("No Node Selected")
                        .font(.headline)
                    Text("Select a Base, Group, Folder, or Point node on the canvas to inspect its profile pictures, combined nodes, metadata, and connections.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(
            minWidth: isFloating ? (floatingWidth ?? 275) : 280,
            idealWidth: isFloating ? (floatingWidth ?? 305) : 325,
            maxWidth: isFloating ? (floatingWidth ?? 320) : 365
        )
        .background {
            if isFloating {
                RoundedRectangle(cornerRadius: 14)
                    .fill(.ultraThinMaterial)
                    .shadow(color: .black.opacity(0.45), radius: 16, x: -4, y: 4)
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        }
        .overlay {
            if isFloating {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: isFloating ? 14 : 0))
    }

    // MARK: - Header

    @ViewBuilder
    private func headerSection(for node: OSINTNode) -> some View {
        HStack(spacing: 12) {
            ZStack {
                if node.type != .folder,
                   let firstPic = node.pictures.first,
                   let nsImg = firstPic.thumbnail(maxPixelSize: 96) ?? firstPic.nsImage {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 42, height: 42)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(node.type.color, lineWidth: 2))
                } else {
                    Circle()
                        .fill(node.type.color.opacity(0.2))
                        .frame(width: 42, height: 42)
                    Image(systemName: node.type.systemIcon)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(node.type.color)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(headerBadgeTitle(for: node.type))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(node.type.color)
                Text(node.label)
                    .font(.headline)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                var updated = node
                updated.isPinned.toggle()
                viewModel.selectedNode = updated
            } label: {
                DelayedInlineHoverLabel(
                    title: node.isPinned ? "Unpin Node Position" : "Pin Node Position",
                    systemImage: node.isPinned ? "pin.fill" : "pin",
                    tintColor: node.isPinned ? .orange : .secondary
                )
            }
            .buttonStyle(.borderless)

            Button(role: .destructive) {
                viewModel.deleteNode(node.id)
            } label: {
                DelayedInlineHoverLabel(
                    title: "Delete Node",
                    systemImage: "trash",
                    tintColor: .red
                )
            }
            .buttonStyle(.borderless)

            if isFloating, let onClose {
                Button {
                    onClose()
                } label: {
                    DelayedInlineHoverLabel(
                        title: "Close Inspector",
                        systemImage: "xmark.circle.fill",
                        tintColor: .secondary
                    )
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func headerBadgeTitle(for type: NodeType) -> String {
        switch type {
        case .base: return "BASE NODE"
        case .group: return "COMBINED NODE GROUP"
        case .folder: return "PICTURE FOLDER"
        default: return "POINT NODE"
        }
    }

    // MARK: - Pictures in Node Profiles & Picture Folders

    @ViewBuilder
    private func picturesSection(for node: OSINTNode, isFolder: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    isFolder ? "Folder Pictures (\(node.pictures.count))" : "Profile Pictures (\(node.pictures.count))",
                    systemImage: isFolder ? "folder.fill" : "photo.on.rectangle.angled"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(isFolder ? node.type.color : .secondary)

                Spacer()

                Button {
                    viewModel.pickAndAddPictures(to: node.id)
                } label: {
                    Label("Add Picture", systemImage: "plus.photo")
                        .font(.caption)
                }
                .buttonStyle(.borderedProminent)
                .tint(isFolder ? node.type.color.opacity(0.85) : .accentColor)
                .controlSize(.small)
                .delayedHoverName(isFolder ? "Add Pictures to Folder" : "Add Picture to Node Profile")
            }

            if node.pictures.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: isFolder ? "folder.badge.plus" : "person.crop.rectangle.badge.plus")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(
                        isFolder
                        ? "This folder is empty. Click \"Add Picture\" to store screenshots or evidence photos inside this folder."
                        : "No profile pictures attached yet. Click \"Add Picture\" to add avatars or OSINT photos."
                    )
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(Array(node.pictures.enumerated()), id: \.element.id) { index, pic in
                        pictureThumbnailCard(pic: pic, isPrimary: index == 0 && !isFolder, in: node)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func pictureThumbnailCard(pic: NodePicture, isPrimary: Bool, in node: OSINTNode) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                if let nsImg = pic.thumbnail(maxPixelSize: 280) ?? pic.nsImage {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 82)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .onTapGesture {
                            previewPicture = pic
                        }
                }

                if isPrimary {
                    Text("Avatar")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.accentColor, in: Capsule())
                        .padding(4)
                }
            }

            HStack(spacing: 4) {
                TextField("Caption", text: Binding(
                    get: { pic.title },
                    set: { viewModel.updatePictureTitle(pic.id, in: node.id, newTitle: $0) }
                ))
                .font(.caption2)
                .textFieldStyle(.plain)
                .lineLimit(1)

                Menu {
                    Button {
                        previewPicture = pic
                    } label: {
                        Label("Preview Full Size", systemImage: "magnifyingglass")
                    }

                    if node.type != .folder {
                        Button {
                            viewModel.setPrimaryPicture(pic.id, in: node.id)
                        } label: {
                            Label("Set as Primary Profile Avatar", systemImage: "person.crop.circle.badge.checkmark")
                        }

                        Menu("Move to Picture Folder") {
                            Button {
                                viewModel.sendPictureToFolder(pic, from: node.id, targetFolderId: nil, move: true)
                            } label: {
                                Label("New Picture Folder", systemImage: "folder.badge.plus")
                            }

                            ForEach(viewModel.availableFolders) { folder in
                                Button {
                                    viewModel.sendPictureToFolder(pic, from: node.id, targetFolderId: folder.id, move: true)
                                } label: {
                                    Label(folder.label, systemImage: "folder.fill")
                                }
                            }
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        viewModel.removePicture(pic.id, from: node.id)
                    } label: {
                        Label("Delete Picture", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .frame(width: 18)
                .delayedHoverName("Picture Actions")
            }
        }
        .padding(5)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Group Management (Combining Nodes into One)

    @ViewBuilder
    private func groupMembersSection(for groupNode: OSINTNode) -> some View {
        let combinableNodes = viewModel.graph.nodes.filter { $0.id != groupNode.id && $0.type != .base }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Combined Nodes (\(groupNode.groupedNodes.count))", systemImage: "rectangle.3.group.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(groupNode.type.color)

                Spacer()

                if !combinableNodes.isEmpty {
                    Menu {
                        ForEach(combinableNodes) { candidate in
                            Button {
                                viewModel.combineNode(candidate.id, intoGroup: groupNode.id)
                            } label: {
                                Label("Combine \"\(candidate.label)\" (\(candidate.type.rawValue))", systemImage: candidate.type.systemIcon)
                            }
                        }
                    } label: {
                        Label("Add Node", systemImage: "plus.square.on.square")
                            .font(.caption)
                    }
                    .controlSize(.small)
                    .delayedHoverName("Combine Another Canvas Node into Group")
                }

                if !groupNode.groupedNodes.isEmpty {
                    Button {
                        viewModel.ungroupAll(groupId: groupNode.id)
                    } label: {
                        Text("Ungroup All")
                            .font(.caption2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .delayedHoverName("Expand All Combined Nodes Back to Canvas")
                }
            }

            if groupNode.groupedNodes.isEmpty {
                Text("No nodes combined into this group yet. Use \"Add Node\" above or right-click any node on the canvas to combine it into this group.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(8)
                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(groupNode.groupedNodes) { member in
                    HStack(spacing: 8) {
                        Image(systemName: member.type.systemIcon)
                            .foregroundStyle(member.type.color)
                            .frame(width: 18)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(member.label)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text("\(member.type.rawValue)\(member.subtitle.isEmpty ? "" : " • \(member.subtitle)")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Button {
                            viewModel.extractNodeFromGroup(member.id, fromGroup: groupNode.id)
                        } label: {
                            DelayedInlineHoverLabel(
                                title: "Extract Node from Group",
                                systemImage: "arrow.up.right.square",
                                tintColor: .secondary
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(7)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    @ViewBuilder
    private func combineIntoGroupBar(for node: OSINTNode) -> some View {
        if node.type != .base {
            HStack {
                Text("Node Grouping")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button {
                        viewModel.createGroup(combining: [node.id], title: "\(node.label) Group")
                    } label: {
                        Label("Create New Group with This Node", systemImage: "rectangle.3.group.fill")
                    }

                    let existingGroups = viewModel.availableGroups.filter { $0.id != node.id }
                    if !existingGroups.isEmpty {
                        Divider()
                        ForEach(existingGroups) { grp in
                            Button {
                                viewModel.combineNode(node.id, intoGroup: grp.id)
                            } label: {
                                Label("Combine into \"\(grp.label)\"", systemImage: "arrow.right.doc.on.clipboard")
                            }
                        }
                    }
                } label: {
                    Label("Combine into Group", systemImage: "rectangle.3.group.fill")
                        .font(.caption)
                }
                .controlSize(.small)
                .delayedHoverName("Combine This Node into a Group")
            }
            Divider()
        }
    }

    // MARK: - Quick Attach Point Nodes, Groups & Folders

    @ViewBuilder
    private func quickAttachSection(for node: OSINTNode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Attach Node / Folder")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    viewModel.connectingFromNodeId = node.id
                } label: {
                    Label("Link Existing", systemImage: "link.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .delayedHoverName("Connect to Existing Node")
            }

            // Dedicated Group & Picture Folder buttons
            HStack(spacing: 6) {
                Button {
                    viewModel.addNode(
                        type: .folder,
                        attachTo: node.id,
                        relationship: "pictures folder"
                    )
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(NodeType.folder.color)
                        Text("+ Picture Folder")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(NodeType.folder.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .delayedHoverName("Attach New Picture Folder")

                Button {
                    viewModel.addNode(
                        type: .group,
                        attachTo: node.id,
                        relationship: "group"
                    )
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.3.group.fill")
                            .foregroundStyle(NodeType.group.color)
                        Text("+ Node Group")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(NodeType.group.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .delayedHoverName("Attach New Combined Node Group")
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(NodeType.pointTypes) { pointType in
                    Button {
                        viewModel.addNode(
                            type: pointType,
                            attachTo: node.id,
                            relationship: defaultRelationship(for: pointType)
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: pointType.systemIcon)
                                .foregroundStyle(pointType.color)
                            Text("+ \(pointType.rawValue)")
                                .font(.caption)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(pointType.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Attach New \(pointType.rawValue) Node")
                }
            }
        }
    }

    private func defaultRelationship(for type: NodeType) -> String {
        switch type {
        case .base: return "target"
        case .group: return "group"
        case .folder: return "pictures folder"
        case .account: return "account"
        case .person: return "associate"
        case .place: return "located at"
        case .name: return "alias"
        case .event: return "involved in"
        case .custom: return "note"
        }
    }

    // MARK: - Identity, Metadata, Notes, Connections

    @ViewBuilder
    private func identitySection(for node: OSINTNode) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Identity & Classification")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            LabeledContent("Type") {
                Picker("", selection: Binding(
                    get: { node.type },
                    set: { newType in
                        var updated = node
                        updated.type = newType
                        viewModel.selectedNode = updated
                    }
                )) {
                    ForEach(NodeType.allCases) { type in
                        Label(type.rawValue, systemImage: type.systemIcon)
                            .tag(type)
                    }
                }
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Label / Identifier")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                TextField("e.g. @username, Full Name, Folder Name", text: Binding(
                    get: { node.label },
                    set: { newVal in
                        var updated = node
                        updated.label = newVal
                        viewModel.selectedNode = updated
                    }
                ))
                .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Subtitle / Platform / Role")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                TextField("e.g. GitHub, Primary Subject, Picture Folder", text: Binding(
                    get: { node.subtitle },
                    set: { newVal in
                        var updated = node
                        updated.subtitle = newVal
                        viewModel.selectedNode = updated
                    }
                ))
                .textFieldStyle(.roundedBorder)
            }
        }
    }

    @ViewBuilder
    private func geolocationSection(for node: OSINTNode) -> some View {
        let loc = viewModel.resolvedLocation(for: node)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Globe & Map Location", systemImage: "globe.europe.africa.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.cyan)

                Spacer()

                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        viewModel.viewMode = .globe
                    }
                    viewModel.focusOnNode(node.id, zoomToStreetLevel: true)
                } label: {
                    Label("View on Globe", systemImage: "location.magnifyingglass")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan.opacity(0.8))
                .controlSize(.mini)
                .delayedHoverName("Switch to Globe & Zoom to Street Map")
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(loc.isExact ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(loc.isExact ? "Pinned GPS Coordinates" : "Cluster Estimated Position")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(loc.isExact ? .green : .orange)
                Spacer()
                Text(String(format: "%.4f°, %.4f°", loc.latitude, loc.longitude))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Location Label / City")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField("e.g. Riga, Latvia or 56.9496, 24.1052", text: Binding(
                        get: { node.locationName },
                        set: { newVal in
                            var updated = node
                            updated.locationName = newVal
                            if let parsed = OSINTNode.parseCoordinatePair(from: newVal) {
                                updated.latitude = parsed.lat
                                updated.longitude = parsed.lon
                            } else if let known = GraphViewModel.lookupKnownPlace(in: newVal) {
                                updated.latitude = known.lat
                                updated.longitude = known.lon
                            }
                            viewModel.selectedNode = updated
                        }
                    ))
                    .textFieldStyle(.roundedBorder)

                    Button {
                        withAnimation(.spring(duration: 0.25)) {
                            viewModel.viewMode = .globe
                        }
                        viewModel.isPlacingNodeLocationOnMap = true
                    } label: {
                        DelayedInlineHoverLabel(
                            title: "Click Globe / Map to Pin Location",
                            systemImage: "mappin.and.ellipse",
                            tintColor: .green
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                ForEach(ExternalMapService.allCases) { service in
                    Button {
                        viewModel.openInExternalMap(service, for: node)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: service.systemIcon)
                                .font(.system(size: 9))
                            Text(service == .openStreetMap ? "OSM" : service.rawValue.replacingOccurrences(of: " Maps", with: ""))
                                .font(.caption2.weight(.medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .delayedHoverName("Open Node Location in \(service.rawValue)")
                }
            }
        }
    }

    @ViewBuilder
    private func metadataSection(for node: OSINTNode) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("OSINT Attributes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if node.metadata.isEmpty {
                Text("No attributes added yet (e.g., IP, Email, PGP, URL).")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(node.metadata) { item in
                    HStack(spacing: 6) {
                        Text(item.key)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 80, alignment: .leading)
                        Text(item.value)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            var updated = node
                            updated.metadata.removeAll { $0.id == item.id }
                            viewModel.selectedNode = updated
                        } label: {
                            DelayedInlineHoverLabel(
                                title: "Remove Attribute",
                                systemImage: "xmark.circle.fill",
                                tintColor: .secondary
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack(spacing: 6) {
                TextField("Key", text: $newMetaKey)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 85)
                TextField("Value", text: $newMetaValue)
                    .textFieldStyle(.roundedBorder)
                Button {
                    let k = newMetaKey.trimmingCharacters(in: .whitespaces)
                    let v = newMetaValue.trimmingCharacters(in: .whitespaces)
                    guard !k.isEmpty, !v.isEmpty else { return }
                    var updated = node
                    updated.metadata.append(MetadataEntry(key: k, value: v))
                    viewModel.selectedNode = updated
                    newMetaKey = ""
                    newMetaValue = ""
                } label: {
                    DelayedInlineHoverLabel(
                        title: "Add OSINT Attribute",
                        systemImage: "plus.circle.fill",
                        tintColor: .accentColor
                    )
                }
                .buttonStyle(.borderless)
                .disabled(newMetaKey.trimmingCharacters(in: .whitespaces).isEmpty ||
                          newMetaValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    @ViewBuilder
    private func notesSection(for node: OSINTNode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Investigation Notes")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            TextEditor(text: Binding(
                get: { node.notes },
                set: { newVal in
                    var updated = node
                    updated.notes = newVal
                    viewModel.selectedNode = updated
                }
            ))
            .font(.system(.caption, design: .monospaced))
            .frame(minHeight: 85, maxHeight: 140)
            .padding(4)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private func connectionsSection(for node: OSINTNode) -> some View {
        let edges = viewModel.connectedEdges(for: node.id)
        VStack(alignment: .leading, spacing: 8) {
            Text("Connections (\(edges.count))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            if edges.isEmpty {
                Text("Not connected to any nodes.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(edges) { edge in
                    if let neighbor = viewModel.otherNode(in: edge, from: node.id) {
                        HStack(spacing: 8) {
                            Image(systemName: neighbor.type.systemIcon)
                                .foregroundStyle(neighbor.type.color)
                                .frame(width: 16)

                            VStack(alignment: .leading, spacing: 2) {
                                Button {
                                    viewModel.selectedNodeId = neighbor.id
                                } label: {
                                    Text(neighbor.label)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                .delayedHoverName("Jump to \(neighbor.label)")

                                TextField("Relationship", text: Binding(
                                    get: { edge.label },
                                    set: { viewModel.updateEdgeLabel(edgeId: edge.id, label: $0) }
                                ))
                                .font(.caption2)
                                .textFieldStyle(.plain)
                                .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Button {
                                viewModel.removeEdge(edgeId: edge.id)
                            } label: {
                                DelayedInlineHoverLabel(
                                    title: "Remove Connection",
                                    systemImage: "link.icloud.fill"
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(6)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
    }
}

struct PicturePreviewSheet: View {
    let picture: NodePicture
    let node: OSINTNode
    @ObservedObject var viewModel: GraphViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: node.type == .folder ? "folder.fill" : "photo")
                    .foregroundStyle(node.type.color)
                Text(picture.title)
                    .font(.headline)
                Spacer()
                Button("Close") {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)
                .delayedHoverName("Close Preview")
            }

            if let nsImg = picture.nsImage {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 640, maxHeight: 460)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                    )
            }

            HStack {
                if node.type != .folder {
                    Button {
                        viewModel.setPrimaryPicture(picture.id, in: node.id)
                        onClose()
                    } label: {
                        Label("Use as Node Profile Avatar", systemImage: "person.crop.circle.badge.checkmark")
                    }
                    .delayedHoverName("Set as Node Avatar")

                    Menu {
                        Button {
                            viewModel.sendPictureToFolder(picture, from: node.id, targetFolderId: nil, move: true)
                            onClose()
                        } label: {
                            Label("New Picture Folder", systemImage: "folder.badge.plus")
                        }

                        ForEach(viewModel.availableFolders) { folder in
                            Button {
                                viewModel.sendPictureToFolder(picture, from: node.id, targetFolderId: folder.id, move: true)
                                onClose()
                            } label: {
                                Label(folder.label, systemImage: "folder.fill")
                            }
                        }
                    } label: {
                        Label("Move to Picture Folder", systemImage: "folder.fill")
                    }
                    .delayedHoverName("Move Picture into a Folder")
                }

                Spacer()

                Button(role: .destructive) {
                    viewModel.removePicture(picture.id, from: node.id)
                    onClose()
                } label: {
                    Label("Delete Picture", systemImage: "trash")
                }
                .delayedHoverName("Delete Picture")
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 380)
    }
}
