import Foundation
import SceneKit
import AppKit
import NoirCore

enum MouseFinish: String, CaseIterable, Identifiable {
    case white = "White"
    case black = "Black"

    var id: String { rawValue }
}

enum Mouse3DPart: String, CaseIterable, Identifiable {
    case leftButton
    case rightButton
    case scrollWheel
    case sideBack
    case sideForward
    case dpiButton
    case dpiLogoLed
    case shellTop
    case shellSide
    case wheelRim
    case bottomPlate
    case skates
    case internalPart

    var id: String { rawValue }

    var buttonIndex: Int? {
        switch self {
        case .leftButton: return 0
        case .rightButton: return 1
        case .scrollWheel: return 2
        case .sideBack: return 3
        case .sideForward: return 4
        case .dpiButton: return 5
        default: return nil
        }
    }

    var displayName: String {
        switch self {
        case .leftButton: return "Left Click (Button 1)"
        case .rightButton: return "Right Click (Button 2)"
        case .scrollWheel: return "Middle Click / Scroll (Button 3)"
        case .sideBack: return "Back (Button 4)"
        case .sideForward: return "Forward (Button 5)"
        case .dpiButton: return "DPI Cycle (Button 6)"
        case .dpiLogoLed: return "DPI Button Light"
        default: return "Mouse Shell"
        }
    }

    static func from(buttonIndex: Int) -> Mouse3DPart? {
        switch buttonIndex {
        case 0: return .leftButton
        case 1: return .rightButton
        case 2: return .scrollWheel
        case 3: return .sideBack
        case 4: return .sideForward
        case 5: return .dpiButton
        default: return nil
        }
    }
}

enum CameraPreset: String, CaseIterable, Identifiable {
    case perspective = "3/4"
    case top = "Top"
    case front = "Front"
    case side = "Side"
    case rear = "Logo"

    var id: String { rawValue }
}

@MainActor
final class GLBSceneLoader {
    private static var cachedTemplateRoot: SCNNode?

    static func purgeCache() {
        cachedTemplateRoot = nil
    }

    static func loadMouseSceneRoot() -> SCNNode? {
        if let template = cachedTemplateRoot {
            return cloneWithUniqueMaterials(template)
        }

        let url = Bundle.main.url(forResource: "noir-m1-nex", withExtension: "glb")
            ?? Bundle.module.url(forResource: "noir-m1-nex", withExtension: "glb")
        guard let url, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        guard let root = parseGLB(data: data) else {
            return nil
        }
        cachedTemplateRoot = root
        return cloneWithUniqueMaterials(root)
    }

    private static func cloneWithUniqueMaterials(_ root: SCNNode) -> SCNNode {
        let copy = root.clone()
        copy.enumerateChildNodes { node, _ in
            guard let geom = node.geometry, let geomCopy = geom.copy() as? SCNGeometry else { return }
            geomCopy.materials = geom.materials.compactMap { $0.copy() as? SCNMaterial }
            node.geometry = geomCopy
        }
        return copy
    }

    // MARK: - GLB Binary Parser

    private struct GLTFDoc: Decodable {
        let scene: Int?
        let scenes: [GLTFScene]
        let nodes: [GLTFNode]
        let meshes: [GLTFMesh]
        let accessors: [GLTFAccessor]
        let bufferViews: [GLTFBufferView]
        let materials: [GLTFMaterial]?
    }

    private struct GLTFScene: Decodable {
        let nodes: [Int]
    }

    private struct GLTFNode: Decodable {
        let name: String?
        let mesh: Int?
        let children: [Int]?
        let matrix: [Double]?
        let translation: [Double]?
        let rotation: [Double]?
        let scale: [Double]?
    }

    private struct GLTFMesh: Decodable {
        let name: String?
        let primitives: [GLTFPrimitive]
    }

    private struct GLTFPrimitive: Decodable {
        let attributes: [String: Int]
        let indices: Int?
        let material: Int?
        let mode: Int?
    }

    private struct GLTFAccessor: Decodable {
        let bufferView: Int?
        let byteOffset: Int?
        let componentType: Int
        let count: Int
        let type: String
    }

    private struct GLTFBufferView: Decodable {
        let buffer: Int
        let byteOffset: Int?
        let byteLength: Int
        let byteStride: Int?
    }

    private struct GLTFMaterial: Decodable {
        let name: String?
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        var value: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &value) { ptr in
            data.copyBytes(to: ptr, from: offset..<(offset + 4))
        }
        return UInt32(littleEndian: value)
    }

    private static func parseGLB(data: Data) -> SCNNode? {
        guard data.count >= 20 else { return nil }
        let magic = readUInt32LE(data, at: 0)
        let version = readUInt32LE(data, at: 4)
        guard magic == 0x46546C67, version == 2 else { return nil }

        let jsonLength = Int(readUInt32LE(data, at: 12))
        let jsonType = readUInt32LE(data, at: 16)
        guard jsonType == 0x4E4F534A, 20 + jsonLength <= data.count else { return nil }

        let binHeaderOffset = 20 + jsonLength
        guard binHeaderOffset + 8 <= data.count else { return nil }
        let binLength = Int(readUInt32LE(data, at: binHeaderOffset))
        let binType = readUInt32LE(data, at: binHeaderOffset + 4)
        guard binType == 0x004E4942 else { return nil }
        let binStart = binHeaderOffset + 8
        let binEnd = min(data.count, binStart + binLength)

        let modelContainer = SCNNode()
        modelContainer.name = "mouse_model_container"

        let parsed: Bool = data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            let jsonData = Data(
                bytesNoCopy: UnsafeMutableRawPointer(mutating: base.advanced(by: 20)),
                count: jsonLength,
                deallocator: .none
            )
            guard let doc = try? JSONDecoder().decode(GLTFDoc.self, from: jsonData) else {
                return false
            }
            let sceneIdx = doc.scene ?? 0
            guard sceneIdx < doc.scenes.count else { return false }

            let binRaw = UnsafeRawBufferPointer(rebasing: raw[binStart..<binEnd])
            for rootIdx in doc.scenes[sceneIdx].nodes {
                buildNode(index: rootIdx, doc: doc, binRaw: binRaw, parent: modelContainer)
            }
            return true
        }
        guard parsed else { return nil }

        // Center mouse at origin, rotate -90 deg X so +Z (top) faces +Y (up) and +Y (front) faces -Z
        let (minV, maxV) = modelContainer.boundingBox
        let center = SCNVector3(
            (minV.x + maxV.x) * 0.5,
            (minV.y + maxV.y) * 0.5,
            (minV.z + maxV.z) * 0.5
        )
        let pivot = SCNNode()
        pivot.name = "mouse_root_pivot"
        modelContainer.position = SCNVector3(-center.x, -center.y, -center.z)

        let holder = SCNNode()
        holder.addChildNode(modelContainer)
        holder.eulerAngles = SCNVector3(-CGFloat.pi / 2.0, 0, 0)
        pivot.addChildNode(holder)

        // Attach subtle omni point light near scroll wheel for realistic DPI glow
        if let wheelNode = findChild(named: "part:\(Mouse3DPart.wheelRim.rawValue)", in: pivot) {
            let (wMin, wMax) = wheelNode.boundingBox
            let localCenter = SCNVector3(
                (wMin.x + wMax.x) * 0.5,
                (wMin.y + wMax.y) * 0.5,
                (wMin.z + wMax.z) * 0.5
            )
            let worldCenter = pivot.convertPosition(localCenter, from: wheelNode)
            let glowNode = SCNNode()
            glowNode.name = "wheel_glow_light"
            glowNode.position = worldCenter
            let light = SCNLight()
            light.type = .omni
            light.categoryBitMask = 0x2
            light.intensity = 0
            light.attenuationStartDistance = 0.002
            light.attenuationEndDistance = 0.020
            light.attenuationFalloffExponent = 2.0
            glowNode.light = light
            pivot.addChildNode(glowNode)
        }

        return pivot
    }

    private static func findChild(named target: String, in node: SCNNode) -> SCNNode? {
        if node.name == target { return node }
        for child in node.childNodes {
            if let found = findChild(named: target, in: child) {
                return found
            }
        }
        return nil
    }

    private static func buildNode(index: Int, doc: GLTFDoc, binRaw: UnsafeRawBufferPointer, parent: SCNNode) {
        guard index < doc.nodes.count else { return }
        let gltfNode = doc.nodes[index]

        // Skip camera node
        if gltfNode.name == "active" && gltfNode.mesh == nil && (gltfNode.children?.isEmpty ?? true) {
            return
        }

        let scnNode = SCNNode()
        scnNode.transform = nodeTransform(gltfNode)

        if let meshIdx = gltfNode.mesh, meshIdx < doc.meshes.count {
            let mesh = doc.meshes[meshIdx]
            if meshIdx == 50, let prim = mesh.primitives.first {
                // Split combined thumb side button mesh into Back (Button 4) and Forward (Button 5)
                let (backGeo, fwdGeo) = splitSideButtonsGeometry(prim: prim, doc: doc, binRaw: binRaw)
                if let backGeo {
                    let backNode = SCNNode(geometry: backGeo)
                    backNode.name = "part:\(Mouse3DPart.sideBack.rawValue)"
                    scnNode.addChildNode(backNode)
                }
                if let fwdGeo {
                    let fwdNode = SCNNode(geometry: fwdGeo)
                    fwdNode.name = "part:\(Mouse3DPart.sideForward.rawValue)"
                    scnNode.addChildNode(fwdNode)
                }
            } else {
                let part = classifyPart(nodeIndex: index, meshIndex: meshIdx)
                // Skip hidden internal PCB/microswitch meshes to keep rendering crisp and fast
                if part != .internalPart {
                    if let prim = mesh.primitives.first, let geo = makeGeometry(prim: prim, doc: doc, binRaw: binRaw, part: part) {
                        scnNode.geometry = geo
                    }
                    scnNode.name = "part:\(part.rawValue)"
                    scnNode.categoryBitMask = (part == .wheelRim || part == .scrollWheel) ? 0x3 : 0x1
                    if part == .dpiLogoLed {
                        // Tiny +Z offset prevents z-fighting with backing cutout mesh 95
                        scnNode.position.z += 0.05
                    }
                }
            }
        }

        parent.addChildNode(scnNode)

        for childIdx in gltfNode.children ?? [] {
            buildNode(index: childIdx, doc: doc, binRaw: binRaw, parent: scnNode)
        }
    }

    private static func nodeTransform(_ node: GLTFNode) -> SCNMatrix4 {
        if let m = node.matrix, m.count == 16 {
            return SCNMatrix4(
                m11: CGFloat(m[0]), m12: CGFloat(m[1]), m13: CGFloat(m[2]), m14: CGFloat(m[3]),
                m21: CGFloat(m[4]), m22: CGFloat(m[5]), m23: CGFloat(m[6]), m24: CGFloat(m[7]),
                m31: CGFloat(m[8]), m32: CGFloat(m[9]), m33: CGFloat(m[10]), m34: CGFloat(m[11]),
                m41: CGFloat(m[12]), m42: CGFloat(m[13]), m43: CGFloat(m[14]), m44: CGFloat(m[15])
            )
        }
        var mat = SCNMatrix4Identity
        if let t = node.translation, t.count == 3 {
            mat = SCNMatrix4Translate(mat, CGFloat(t[0]), CGFloat(t[1]), CGFloat(t[2]))
        }
        if let s = node.scale, s.count == 3 {
            mat = SCNMatrix4Scale(mat, CGFloat(s[0]), CGFloat(s[1]), CGFloat(s[2]))
        }
        return mat
    }

    private static func classifyPart(nodeIndex: Int, meshIndex: Int) -> Mouse3DPart {
        switch meshIndex {
        case 0, 1: return .rightButton
        case 2, 3: return .leftButton
        case 4, 5, 94: return .shellTop
        case 6, 7, 112, 116: return .shellSide
        case 50: return .sideBack // Handled via splitSideButtonsGeometry
        case 95: return .shellTop // Backing under palm logo
        case 100: return .bottomPlate // Lower trim (no physical LED strip on M1-Nex)
        case 104: return .dpiLogoLed
        case 105: return .wheelRim
        case 107: return .scrollWheel
        case 108, 109, 110: return .bottomPlate
        case 114, 115: return .skates
        case 123: return .dpiButton
        case 103: return .bottomPlate
        default: return .internalPart
        }
    }

    private struct VertexKey: Hashable {
        let px: UInt32
        let py: UInt32
        let pz: UInt32
        let nx: UInt16
        let ny: UInt16
        let nz: UInt16
    }

    private struct PackedVec3Accessor {
        let count: Int
        let offset: Int
        let stride: Int
    }

    private static func resolveVec3Accessor(
        accIdx: Int?,
        doc: GLTFDoc,
        binDataCount: Int
    ) -> PackedVec3Accessor? {
        guard let accIdx, accIdx < doc.accessors.count else { return nil }
        let acc = doc.accessors[accIdx]
        guard acc.count > 0,
              acc.componentType == 5126, // FLOAT
              let bvIdx = acc.bufferView,
              bvIdx < doc.bufferViews.count
        else { return nil }
        let bv = doc.bufferViews[bvIdx]
        let stride = bv.byteStride ?? 12
        let offset = (bv.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        guard offset >= 0,
              stride >= 12,
              offset + (acc.count - 1) * stride + 12 <= binDataCount
        else { return nil }
        return PackedVec3Accessor(count: acc.count, offset: offset, stride: stride)
    }

    private static func makeGeometry(
        prim: GLTFPrimitive,
        doc: GLTFDoc,
        binRaw: UnsafeRawBufferPointer,
        part: Mouse3DPart
    ) -> SCNGeometry? {
        guard let posInfo = resolveVec3Accessor(accIdx: prim.attributes["POSITION"], doc: doc, binDataCount: binRaw.count),
              let indicesIdx = prim.indices,
              indicesIdx < doc.accessors.count
        else { return nil }

        let idxAcc = doc.accessors[indicesIdx]
        guard idxAcc.count >= 3,
              let bvIdx = idxAcc.bufferView,
              bvIdx < doc.bufferViews.count
        else { return nil }
        let idxBV = doc.bufferViews[bvIdx]
        let idxOffset = (idxBV.byteOffset ?? 0) + (idxAcc.byteOffset ?? 0)
        let srcBytesPerIndex = idxAcc.componentType == 5125 ? 4 : 2
        let idxByteLen = idxAcc.count * srcBytesPerIndex
        guard idxOffset >= 0, idxOffset + idxByteLen <= binRaw.count else { return nil }

        let normInfo = resolveVec3Accessor(accIdx: prim.attributes["NORMAL"], doc: doc, binDataCount: binRaw.count)
        let hasNormals = normInfo != nil && normInfo!.count == posInfo.count

        // Weld identical (position, Float16-normal) vertices and compact indices to UInt16 when possible.
        var remap = [UInt32](repeating: 0, count: posInfo.count)
        var uniquePosBytes: [UInt32] = []
        uniquePosBytes.reserveCapacity(posInfo.count * 3)
        var uniqueNormBits: [UInt16] = []
        if hasNormals {
            uniqueNormBits.reserveCapacity(posInfo.count * 3)
        }
        var seen: [VertexKey: UInt32] = Dictionary(minimumCapacity: posInfo.count)
        var uniqueCount: UInt32 = 0

        for i in 0..<posInfo.count {
            let pOff = posInfo.offset + i * posInfo.stride
            let px = UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: pOff, as: UInt32.self))
            let py = UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: pOff + 4, as: UInt32.self))
            let pz = UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: pOff + 8, as: UInt32.self))

            let nx: UInt16
            let ny: UInt16
            let nz: UInt16
            if let normInfo, hasNormals {
                let nOff = normInfo.offset + i * normInfo.stride
                let fx = Float(bitPattern: UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: nOff, as: UInt32.self)))
                let fy = Float(bitPattern: UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: nOff + 4, as: UInt32.self)))
                let fz = Float(bitPattern: UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: nOff + 8, as: UInt32.self)))
                nx = Float16(fx).bitPattern
                ny = Float16(fy).bitPattern
                nz = Float16(fz).bitPattern
            } else {
                nx = 0; ny = 0; nz = 0
            }

            let key = VertexKey(px: px, py: py, pz: pz, nx: nx, ny: ny, nz: nz)
            if let existing = seen[key] {
                remap[i] = existing
            } else {
                let newIdx = uniqueCount
                seen[key] = newIdx
                remap[i] = newIdx
                uniqueCount += 1
                uniquePosBytes.append(px)
                uniquePosBytes.append(py)
                uniquePosBytes.append(pz)
                if hasNormals {
                    uniqueNormBits.append(nx)
                    uniqueNormBits.append(ny)
                    uniqueNormBits.append(nz)
                }
            }
        }

        let finalCount = Int(uniqueCount)
        guard finalCount > 0 else { return nil }

        var sources: [SCNGeometrySource] = []
        let posData = uniquePosBytes.withUnsafeBytes { Data($0) }
        sources.append(SCNGeometrySource(
            data: posData,
            semantic: .vertex,
            vectorCount: finalCount,
            usesFloatComponents: true,
            componentsPerVector: 3,
            bytesPerComponent: 4,
            dataOffset: 0,
            dataStride: 12
        ))

        if hasNormals {
            let normData = uniqueNormBits.withUnsafeBytes { Data($0) }
            sources.append(SCNGeometrySource(
                data: normData,
                semantic: .normal,
                vectorCount: finalCount,
                usesFloatComponents: true,
                componentsPerVector: 3,
                bytesPerComponent: 2,
                dataOffset: 0,
                dataStride: 6
            ))
        }

        let useU16 = finalCount <= Int(UInt16.max)
        let idxData: Data
        if useU16 {
            var out = [UInt16](repeating: 0, count: idxAcc.count)
            for i in 0..<idxAcc.count {
                let srcIdx: Int
                if srcBytesPerIndex == 4 {
                    srcIdx = Int(UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: idxOffset + i * 4, as: UInt32.self)))
                } else {
                    srcIdx = Int(UInt16(littleEndian: binRaw.loadUnaligned(fromByteOffset: idxOffset + i * 2, as: UInt16.self)))
                }
                out[i] = srcIdx < remap.count ? UInt16(remap[srcIdx]) : 0
            }
            idxData = out.withUnsafeBytes { Data($0) }
        } else {
            var out = [UInt32](repeating: 0, count: idxAcc.count)
            for i in 0..<idxAcc.count {
                let srcIdx: Int
                if srcBytesPerIndex == 4 {
                    srcIdx = Int(UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: idxOffset + i * 4, as: UInt32.self)))
                } else {
                    srcIdx = Int(UInt16(littleEndian: binRaw.loadUnaligned(fromByteOffset: idxOffset + i * 2, as: UInt16.self)))
                }
                out[i] = srcIdx < remap.count ? remap[srcIdx] : 0
            }
            idxData = out.withUnsafeBytes { Data($0) }
        }

        let element = SCNGeometryElement(
            data: idxData,
            primitiveType: .triangles,
            primitiveCount: idxAcc.count / 3,
            bytesPerIndex: useU16 ? 2 : 4
        )

        let geo = SCNGeometry(sources: sources, elements: [element])
        geo.materials = [defaultMaterial(for: part)]
        return geo
    }

    private static func splitSideButtonsGeometry(
        prim: GLTFPrimitive,
        doc: GLTFDoc,
        binRaw: UnsafeRawBufferPointer
    ) -> (SCNGeometry?, SCNGeometry?) {
        let sources = makeGeometrySources(prim: prim, doc: doc, binRaw: binRaw)
        guard let posIdx = prim.attributes["POSITION"],
              let indicesIdx = prim.indices
        else { return (nil, nil) }

        let posAcc = doc.accessors[posIdx]
        guard let posBVIdx = posAcc.bufferView else { return (nil, nil) }
        let posBV = doc.bufferViews[posBVIdx]
        let posBase = (posBV.byteOffset ?? 0) + (posAcc.byteOffset ?? 0)
        let posStride = posBV.byteStride ?? 12

        let idxAcc = doc.accessors[indicesIdx]
        guard let idxBVIdx = idxAcc.bufferView else { return (nil, nil) }
        let idxBV = doc.bufferViews[idxBVIdx]
        let idxBase = (idxBV.byteOffset ?? 0) + (idxAcc.byteOffset ?? 0)
        let isU32 = idxAcc.componentType == 5125

        var backIndices: [UInt32] = []
        var fwdIndices: [UInt32] = []

        func readIndex(_ i: Int) -> UInt32 {
            if isU32 {
                return UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: idxBase + i * 4, as: UInt32.self))
            } else {
                return UInt32(UInt16(littleEndian: binRaw.loadUnaligned(fromByteOffset: idxBase + i * 2, as: UInt16.self)))
            }
        }

        func readPosY(_ vertexIndex: UInt32) -> Float {
            let offset = posBase + Int(vertexIndex) * posStride + 4
            let bits = UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            return Float(bitPattern: bits)
        }

        let triCount = idxAcc.count / 3
        for t in 0..<triCount {
            let i0 = readIndex(t * 3)
            let i1 = readIndex(t * 3 + 1)
            let i2 = readIndex(t * 3 + 2)
            let avgY = (readPosY(i0) + readPosY(i1) + readPosY(i2)) / 3.0
            if avgY < 2.76 {
                backIndices.append(contentsOf: [i0, i1, i2])
            } else {
                fwdIndices.append(contentsOf: [i0, i1, i2])
            }
        }

        func buildSubGeo(indices: [UInt32], part: Mouse3DPart) -> SCNGeometry? {
            guard !indices.isEmpty else { return nil }
            let maxIdx = indices.max() ?? 0
            let useU16 = maxIdx <= UInt32(UInt16.max)
            let data: Data = useU16
                ? indices.map { UInt16($0) }.withUnsafeBytes { Data($0) }
                : indices.withUnsafeBytes { Data($0) }
            let elem = SCNGeometryElement(
                data: data,
                primitiveType: .triangles,
                primitiveCount: indices.count / 3,
                bytesPerIndex: useU16 ? 2 : 4
            )
            let geo = SCNGeometry(sources: sources, elements: [elem])
            geo.materials = [defaultMaterial(for: part)]
            return geo
        }

        return (
            buildSubGeo(indices: backIndices, part: .sideBack),
            buildSubGeo(indices: fwdIndices, part: .sideForward)
        )
    }

    private static func makeGeometrySources(
        prim: GLTFPrimitive,
        doc: GLTFDoc,
        binRaw: UnsafeRawBufferPointer
    ) -> [SCNGeometrySource] {
        var sources: [SCNGeometrySource] = []

        if let posIdx = prim.attributes["POSITION"],
           let src = makeSource(accIdx: posIdx, semantic: .vertex, components: 3, doc: doc, binRaw: binRaw) {
            sources.append(src)
        }
        if let normIdx = prim.attributes["NORMAL"],
           let src = makeSource(accIdx: normIdx, semantic: .normal, components: 3, doc: doc, binRaw: binRaw) {
            sources.append(src)
        }
        return sources
    }

    private static func makeSource(
        accIdx: Int,
        semantic: SCNGeometrySource.Semantic,
        components: Int,
        doc: GLTFDoc,
        binRaw: UnsafeRawBufferPointer
    ) -> SCNGeometrySource? {
        guard accIdx < doc.accessors.count else { return nil }
        let acc = doc.accessors[accIdx]
        guard acc.count > 0,
              acc.componentType == 5126, // FLOAT
              let bvIdx = acc.bufferView,
              bvIdx < doc.bufferViews.count
        else { return nil }

        let bv = doc.bufferViews[bvIdx]
        let srcBytesPerComponent = 4
        let srcPackedStride = components * srcBytesPerComponent
        let stride = bv.byteStride ?? srcPackedStride
        let offset = (bv.byteOffset ?? 0) + (acc.byteOffset ?? 0)
        guard offset >= 0,
              stride >= srcPackedStride,
              offset + (acc.count - 1) * stride + srcPackedStride <= binRaw.count
        else { return nil }

        // Pack normals as Float16 (half-float) to halve CPU + GPU normal memory with identical shading.
        if semantic == .normal, components == 3 {
            var halfBits = [UInt16](repeating: 0, count: acc.count * 3)
            for i in 0..<acc.count {
                let vOff = offset + i * stride
                for c in 0..<3 {
                    let bits = UInt32(littleEndian: binRaw.loadUnaligned(fromByteOffset: vOff + c * 4, as: UInt32.self))
                    halfBits[i * 3 + c] = Float16(Float(bitPattern: bits)).bitPattern
                }
            }
            let packedData = halfBits.withUnsafeBytes { Data($0) }
            return SCNGeometrySource(
                data: packedData,
                semantic: semantic,
                vectorCount: acc.count,
                usesFloatComponents: true,
                componentsPerVector: components,
                bytesPerComponent: 2,
                dataOffset: 0,
                dataStride: 6
            )
        }

        // Slice or de-interleave into a tightly packed buffer so SceneKit's Metal
        // uploader allocates only this attribute's bytes instead of the whole GLB.
        let packedByteCount = acc.count * srcPackedStride
        let packedData: Data
        if stride == srcPackedStride {
            guard let base = binRaw.baseAddress else { return nil }
            packedData = Data(bytes: base.advanced(by: offset), count: packedByteCount)
        } else {
            var out = Data(count: packedByteCount)
            out.withUnsafeMutableBytes { dstRaw in
                guard let srcBase = binRaw.baseAddress, let dstBase = dstRaw.baseAddress else { return }
                for i in 0..<acc.count {
                    memcpy(
                        dstBase.advanced(by: i * srcPackedStride),
                        srcBase.advanced(by: offset + i * stride),
                        srcPackedStride
                    )
                }
            }
            packedData = out
        }

        return SCNGeometrySource(
            data: packedData,
            semantic: semantic,
            vectorCount: acc.count,
            usesFloatComponents: true,
            componentsPerVector: components,
            bytesPerComponent: srcBytesPerComponent,
            dataOffset: 0,
            dataStride: srcPackedStride
        )
    }

    // MARK: - Dynamic Materials, White/Black Finish, Highlights & LEDs

    private static func defaultMaterial(for part: Mouse3DPart) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.isDoubleSided = true
        applyFinishColors(to: mat, part: part, finish: .white)
        return mat
    }

    static func applyFinish(_ finish: MouseFinish, to root: SCNNode) {
        root.enumerateChildNodes { node, _ in
            guard let name = node.name,
                  name.hasPrefix("part:"),
                  let part = Mouse3DPart(rawValue: String(name.dropFirst(5))),
                  let mat = node.geometry?.firstMaterial
            else { return }
            applyFinishColors(to: mat, part: part, finish: finish)
        }
    }

    private static func applyFinishColors(to mat: SCNMaterial, part: Mouse3DPart, finish: MouseFinish) {
        switch (finish, part) {
        case (.white, .shellTop), (.white, .leftButton), (.white, .rightButton), (.white, .dpiButton):
            mat.diffuse.contents = NSColor(srgbRed: 0.78, green: 0.79, blue: 0.805, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.72)
            mat.metalness.contents = NSNumber(value: 0.0)
        case (.white, .shellSide), (.white, .sideBack), (.white, .sideForward):
            mat.diffuse.contents = NSColor(srgbRed: 0.62, green: 0.64, blue: 0.67, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.74)
            mat.metalness.contents = NSNumber(value: 0.0)
        case (.white, .wheelRim):
            mat.diffuse.contents = NSColor(srgbRed: 0.85, green: 0.86, blue: 0.88, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.25)
            mat.metalness.contents = NSNumber(value: 0.0)
        case (.white, .bottomPlate):
            mat.diffuse.contents = NSColor(srgbRed: 0.25, green: 0.27, blue: 0.30, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.50)
            mat.metalness.contents = NSNumber(value: 0.04)
        case (.white, .skates):
            mat.diffuse.contents = NSColor(srgbRed: 0.80, green: 0.81, blue: 0.83, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.38)
            mat.metalness.contents = NSNumber(value: 0.0)

        case (.black, .shellTop), (.black, .leftButton), (.black, .rightButton), (.black, .dpiButton):
            mat.diffuse.contents = NSColor(srgbRed: 0.11, green: 0.115, blue: 0.13, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.55)
            mat.metalness.contents = NSNumber(value: 0.04)
        case (.black, .shellSide), (.black, .sideBack), (.black, .sideForward):
            mat.diffuse.contents = NSColor(srgbRed: 0.08, green: 0.085, blue: 0.095, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.58)
            mat.metalness.contents = NSNumber(value: 0.04)
        case (.black, .wheelRim):
            mat.diffuse.contents = NSColor(srgbRed: 0.34, green: 0.36, blue: 0.40, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.25)
            mat.metalness.contents = NSNumber(value: 0.0)
        case (.black, .bottomPlate), (.black, .skates):
            mat.diffuse.contents = NSColor(srgbRed: 0.07, green: 0.075, blue: 0.085, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.35)
            mat.metalness.contents = NSNumber(value: 0.05)

        case (_, .scrollWheel):
            mat.diffuse.contents = NSColor(srgbRed: 0.10, green: 0.105, blue: 0.115, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.85)
            mat.metalness.contents = NSNumber(value: 0.0)
        case (_, .dpiLogoLed):
            mat.diffuse.contents = finish == .white
                ? NSColor(srgbRed: 0.14, green: 0.15, blue: 0.18, alpha: 1.0)
                : NSColor(srgbRed: 0.32, green: 0.34, blue: 0.38, alpha: 1.0)
            mat.roughness.contents = NSNumber(value: 0.25)
            mat.metalness.contents = NSNumber(value: 0.0)
        case (_, .internalPart):
            break
        }
    }

    static func applyHighlight(selected: Mouse3DPart?, hovered: Mouse3DPart?, finish: MouseFinish, to root: SCNNode) {
        let softBlue = finish == .white
            ? NSColor(srgbRed: 0.36, green: 0.64, blue: 0.96, alpha: 1.0)
            : NSColor(srgbRed: 0.34, green: 0.62, blue: 0.96, alpha: 1.0)
        let selectedEmission = scaledColor(softBlue, factor: finish == .white ? 0.20 : 0.28)
        let hoveredEmission = scaledColor(softBlue, factor: finish == .white ? 0.13 : 0.18)

        root.enumerateChildNodes { node, _ in
            guard let name = node.name,
                  name.hasPrefix("part:"),
                  let part = Mouse3DPart(rawValue: String(name.dropFirst(5))),
                  part.buttonIndex != nil,
                  let mat = node.geometry?.firstMaterial
            else { return }

            applyFinishColors(to: mat, part: part, finish: finish)

            if part == selected {
                let baseDiffuse = (mat.diffuse.contents as? NSColor) ?? (finish == .white ? .white : .black)
                let blendFraction: CGFloat = finish == .white ? 0.58 : 0.52
                mat.diffuse.contents = baseDiffuse.blended(withFraction: blendFraction, of: softBlue) ?? softBlue
                mat.emission.contents = selectedEmission
            } else if part == hovered {
                let baseDiffuse = (mat.diffuse.contents as? NSColor) ?? (finish == .white ? .white : .black)
                mat.diffuse.contents = baseDiffuse.blended(withFraction: 0.25, of: softBlue) ?? softBlue
                mat.emission.contents = hoveredEmission
            } else {
                mat.emission.contents = NSColor.black
            }
        }
    }

    private static func scaledColor(_ color: NSColor, factor: CGFloat) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color
        return NSColor(
            srgbRed: c.redComponent * factor,
            green: c.greenComponent * factor,
            blue: c.blueComponent * factor,
            alpha: 1.0
        )
    }

    struct LightingTargets {
        weak var wheelGlowLight: SCNLight?
        weak var dpiLogoMaterial: SCNMaterial?
        weak var wheelRimMaterial: SCNMaterial?
    }

    static func lightingTargets(in root: SCNNode) -> LightingTargets {
        var targets = LightingTargets()
        root.enumerateChildNodes { node, _ in
            if node.name == "wheel_glow_light", let light = node.light {
                targets.wheelGlowLight = light
                return
            }
            guard let name = node.name, let mat = node.geometry?.firstMaterial else { return }
            if name == "part:\(Mouse3DPart.dpiLogoLed.rawValue)" {
                targets.dpiLogoMaterial = mat
            } else if name == "part:\(Mouse3DPart.wheelRim.rawValue)" {
                targets.wheelRimMaterial = mat
            }
        }
        return targets
    }

    static func applyLighting(
        dpiLed: DpiLedConfig,
        activeStageColor: NoirCore.RGBColor,
        finish: MouseFinish,
        time: TimeInterval,
        to root: SCNNode
    ) {
        applyLighting(
            dpiLed: dpiLed,
            activeStageColor: activeStageColor,
            finish: finish,
            time: time,
            to: lightingTargets(in: root)
        )
    }

    static func applyLighting(
        dpiLed: DpiLedConfig,
        activeStageColor: NoirCore.RGBColor,
        finish: MouseFinish,
        time: TimeInterval,
        to targets: LightingTargets
    ) {
        let factor = computeDpiLedFactor(dpiLed: dpiLed, time: time)
        let stageBase = NSColor(
            srgbRed: CGFloat(Double(activeStageColor.r) / 255.0),
            green: CGFloat(Double(activeStageColor.g) / 255.0),
            blue: CGFloat(Double(activeStageColor.b) / 255.0),
            alpha: 1.0
        )
        let dpiEmission: NSColor = factor > 0
            ? NSColor(
                srgbRed: stageBase.redComponent * CGFloat(factor * 1.2),
                green: stageBase.greenComponent * CGFloat(factor * 1.2),
                blue: stageBase.blueComponent * CGFloat(factor * 1.2),
                alpha: 1.0
            )
            : .black

        let wheelDiffuse: NSColor
        if factor > 0 {
            wheelDiffuse = stageBase.blended(withFraction: 0.22, of: .white) ?? stageBase
        } else {
            wheelDiffuse = finish == .white
                ? NSColor(srgbRed: 0.85, green: 0.86, blue: 0.88, alpha: 1.0)
                : NSColor(srgbRed: 0.34, green: 0.36, blue: 0.40, alpha: 1.0)
        }

        if let light = targets.wheelGlowLight {
            light.color = stageBase
            light.intensity = CGFloat(150.0 * factor)
        }
        targets.dpiLogoMaterial?.emission.contents = dpiEmission
        if let wheelRim = targets.wheelRimMaterial {
            wheelRim.diffuse.contents = wheelDiffuse
            wheelRim.emission.contents = dpiEmission
        }
    }

    private static func computeDpiLedFactor(dpiLed: DpiLedConfig, time: TimeInterval) -> Double {
        guard dpiLed.enabled, dpiLed.mode > 0 else { return 0.0 }
        let baseBrightness = Double(max(1, min(10, dpiLed.brightness))) / 10.0
        if dpiLed.mode == 2 {
            let freq = 0.4 + Double(dpiLed.speed) * 0.32
            return baseBrightness * (0.2 + 0.8 * (0.5 + 0.5 * sin(time * freq * .pi * 2.0)))
        }
        return baseBrightness
    }
}
