import SwiftUI
import PhotosUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

private enum MealPhotoError: LocalizedError {
    case image, noFood
    var errorDescription: String? {
        switch self {
        case .image: return "Immagine non leggibile. Scegli un'altra foto."
        case .noFood: return "Non è stato possibile riconoscere un pasto. Prova con una foto più chiara."
        }
    }
}

private struct MealPhotoRequest: Encodable {
    let mime = "image/jpeg"
    let image: String
    let context:String
    let total_grams:Double?
    let plate_cm:Double?
}

private enum MealPhotoAI {
    static let maxBytes = 1_500_000
    // Decode at reduced resolution, respecting EXIF orientation, then encode from pixels only.
    // No original EXIF, location, filename, photo ID, date or account data is transmitted.
    static func jpeg(from raw: Data) throws -> Data {
        guard !raw.isEmpty, raw.count <= 60_000_000,
              let source = CGImageSourceCreateWithData(raw as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw MealPhotoError.image }
        for quality in [0.82, 0.64, 0.45] {
            let buffer = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(buffer as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw MealPhotoError.image
            }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            if CGImageDestinationFinalize(destination), buffer.length > 0, buffer.length <= maxBytes {
                return buffer as Data
            }
        }
        throw MealPhotoError.image
    }

    static func estimate(jpeg: Data,context:String,totalGrams:Double?,plateCM:Double?) async throws -> PhotoMealProposal {
        guard !jpeg.isEmpty, jpeg.count <= maxBytes else { throw MealPhotoError.image }
        if ForgePersonalAI.isConfigured {return try await ForgePersonalAI.photo(jpeg:jpeg,context:context,totalGrams:totalGrams,plateCM:plateCM)}
        // Reuse text AI's HTTPS endpoint validation and managed private access header.
        var request = try ForgeAI.makeRequest("meal", description: "Foto del pasto",
            config: ForgeConnection.active()?.dictionary)
        guard let original = request.url, var components = URLComponents(url: original, resolvingAgainstBaseURL: false) else {
            throw ForgeError.unconfigured
        }
        components.path = "/suggest-photo"
        guard let url = components.url else { throw ForgeError.unconfigured }
        request.url = url
        request.timeoutInterval = 48
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        request.httpBody = try encoder.encode(MealPhotoRequest(image:jpeg.base64EncodedString(),context:context,total_grams:totalGrams,plate_cm:plateCM))
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ForgeError.unavailable }
        if http.statusCode == 422 { throw MealPhotoError.noFood }
        if http.statusCode == 429 { throw ForgeError.limit }
        guard http.statusCode == 200, data.count <= 65536 else { throw ForgeError.unavailable }
        let proposal = try JSONDecoder().decode(PhotoMealProposal.self, from: data)
        guard proposal.valid else {throw ForgeError.invalid}
        return proposal
    }
}

@MainActor struct MealPhotoScreen: View {
    let day: String
    @State private var selected: PhotosPickerItem?
    @State private var preparedItem: PhotosPickerItem?
    @State private var jpeg: Data?
    @State private var preview: UIImage?
    @State private var loading = false
    @State private var sending = false
    @State private var error: String?
    @State private var meal: Meal?
    @State private var proposal:PhotoMealProposal?
    @State private var portionContext=""
    @State private var mealWeight=""
    @State private var plateDiameter=""
    @State private var request: Task<Void, Never>?
    @State private var cameraOpen=false

    var body: some View {
        Group {
            if let meal = meal {
                MealEditor(original: meal, allowDelete: false)
            } else if let proposal=proposal { PhotoReview(proposal:proposal,day:day,onConfirm:{meal=$0},onBack:{self.proposal=nil})
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    if let preview = preview {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 280)
                            .background(panel, in: RoundedRectangle(cornerRadius: 16))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .accessibilityLabel("Anteprima foto del pasto")
                    } else {
                        VStack(spacing: 10) {
                            if loading { ProgressView().tint(acid) }
                            else { Image(systemName: "photo.on.rectangle.angled").font(.system(size: 38)).foregroundColor(acid) }
                            Text(loading ? "Preparazione foto…" : "Una foto, il tuo pasto").font(.headline)
                            Text("Inquadra tutto il piatto con buona luce.").font(.subheadline).foregroundColor(subtle)
                        }
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .background(panel, in: RoundedRectangle(cornerRadius: 16))
                    }
                    PhotosPicker(selection: $selected, matching: .images, photoLibrary: .shared()) {
                        Label(preview == nil ? "Scegli una foto" : "Cambia foto", systemImage: "photo")
                    }
                    .buttonStyle(ForgeButtonStyle())
                    .disabled(sending)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { Button{cameraOpen=true}label:{Label("Scatta una foto",systemImage:"camera.fill")}.buttonStyle(ForgeButtonStyle()).disabled(sending || loading) }
                    Text("Solo quando premi il pulsante, la foto ridotta senza metadati sarà inviata a Groq per il riconoscimento. Evita volti e dati personali.")
                        .font(.system(size: 13)).foregroundColor(subtle)
                    HStack{ForgeField(title:"Peso totale reale · g",value:$mealWeight,numeric:true);ForgeField(title:"Diametro piatto · cm",value:$plateDiameter,numeric:true)}
                    ForgeField(title:"Dettagli del piatto (facoltativo)",value:$portionContext).onChange(of:portionContext){if $0.count>240{portionContext=String($0.prefix(240))}}
                    Text("Es. piatto da 26 cm o 150 g di pollo. L’AI stima porzioni e ingredienti; peso reale e condimenti non si vedono sempre dalla foto.")
                        .font(.system(size: 13)).foregroundColor(subtle)
                    if let error = error {
                        Text(error).font(.system(size: 14)).foregroundColor(.red.opacity(0.9))
                    }
                    Button(action: submit) {
                        HStack(spacing: 8) {
                            if sending { ProgressView().tint(.black) }
                            Text(sending ? "Analisi in corso…" : "Invia foto e stima")
                        }
                    }
                    .buttonStyle(ForgeButtonStyle(primary: true))
                    .disabled(jpeg == nil || loading || sending || selected != preparedItem)
                    .opacity(jpeg == nil || loading ? 0.5 : 1)
                }
                .task(id: selected) { await prepare() }
            }
        }
        .fullScreenCover(isPresented:$cameraOpen){MealCameraPicker(onImage:{photo in cameraOpen=false;prepareCamera(photo)},onCancel:{cameraOpen=false}).ignoresSafeArea()}
        .onDisappear { request?.cancel() }
    }

    private func prepareCamera(_ photo:UIImage){
        error=nil;loading=true;jpeg=nil;preview=nil
        guard let raw=photo.jpegData(compressionQuality:0.85) else{loading=false;error=MealPhotoError.image.localizedDescription;return}
        Task{@MainActor in defer{loading=false};do{let bytes=try await Task.detached(priority:.userInitiated){try MealPhotoAI.jpeg(from:raw)}.value;guard let visual=UIImage(data:bytes) else{throw MealPhotoError.image};jpeg=bytes;preview=visual;preparedItem=selected}catch{self.error=MealPhotoError.image.localizedDescription}}
    }
    private func prepare() async {
        preparedItem = nil
        jpeg = nil
        preview = nil
        error = nil
        guard let item = selected else { loading = false; return }
        loading = true
        do {
            guard let raw = try await item.loadTransferable(type: Data.self) else { throw MealPhotoError.image }
            let image = try await Task.detached(priority: .userInitiated) { try MealPhotoAI.jpeg(from: raw) }.value
            try Task.checkCancellation()
            guard selected == item else { return }
            guard let visual = UIImage(data: image) else { throw MealPhotoError.image }
            jpeg = image
            preparedItem = item
            preview = visual
            loading = false
        } catch {
            guard !Task.isCancelled, selected == item else { return }
            loading = false
            self.error = MealPhotoError.image.localizedDescription
        }
    }

    private func submit() {
        guard let image = jpeg, selected == preparedItem, !loading, !sending else { return }
        sending = true
        error = nil
        request = Task { @MainActor in
            defer { sending = false }
            do {
                let weight=asDouble(mealWeight),diameter=asDouble(plateDiameter)
                guard mealWeight.isEmpty || (weight.map{(1...5000).contains($0)} ?? false),plateDiameter.isEmpty || (diameter.map{(8...60).contains($0)} ?? false) else{throw ForgeError.invalid}
                let result = try await MealPhotoAI.estimate(jpeg:image,context:portionContext,totalGrams:weight,plateCM:diameter)
                try Task.checkCancellation()
                // No image is persisted. Review every ingredient and portion before saving.
                proposal=result
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? MealPhotoError)?.localizedDescription ?? (error as? ForgeError)?.localizedDescription ?? ForgeError.unavailable.localizedDescription
            }
        }
    }
}

@MainActor private struct MealCameraPicker:UIViewControllerRepresentable {
    let onImage:(UIImage)->Void;let onCancel:()->Void
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIViewController(context:Context)->UIImagePickerController{let picker=UIImagePickerController();picker.sourceType = .camera;picker.cameraCaptureMode = .photo;picker.delegate=context.coordinator;return picker}
    func updateUIViewController(_ uiViewController:UIImagePickerController,context:Context){}
    final class Coordinator:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let parent:MealCameraPicker;init(_ parent:MealCameraPicker){self.parent=parent}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){if let photo=info[.originalImage] as? UIImage{parent.onImage(photo)}else{parent.onCancel()}}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController){parent.onCancel()}
    }
}

private struct ReviewRow:Identifiable { let id=UUID();var component:MealComponent;var gramsText:String;var unitsText:String="1" }
@MainActor private struct PhotoReview:View {
    let proposal:PhotoMealProposal;let day:String;let onConfirm:(Meal)->Void;let onBack:()->Void
    @State private var rows:[ReviewRow];@State private var problem:String?=nil
    @State private var editingRow:UUID?=nil
    @State private var addIngredient=false
    @State private var ingredientQuery=""
    @State private var measuredTotal=""
    @State private var appliedTotal:Double?=nil
    init(proposal:PhotoMealProposal,day:String,onConfirm:@escaping(Meal)->Void,onBack:@escaping()->Void){self.proposal=proposal;self.day=day;self.onConfirm=onConfirm;self.onBack=onBack;_rows=State(initialValue:proposal.items.map{item in var row=ReviewRow(component:item,gramsText:inputNumber(item.grams,digits:1),unitsText:inputNumber(item.suggested_units ?? 1,digits:1));if let matches=item.online_matches,matches.count==1,let match=matches.first,match.valid{row.component.selected_match=match;row.component.source=match.source;row.component.reference=match.name;if match.basis=="100g"{row.component.per100=match.nutrition}else{row.unitsText=inputNumber((item.suggested_units ?? 1)/max(1,match.serving_units ?? 1),digits:2);row.component.unit_count=asDouble(row.unitsText)}};return row})}
    private var components:[MealComponent]? {
        var result:[MealComponent]=[];for row in rows{guard let grams=asDouble(row.gramsText),grams>=1,grams<=5000 else{return nil};var item=row.component;guard item.reference != "Valori da compilare" else{return nil};item.grams=grams;if let match=item.selected_match,match.basis=="serving"{guard let units=asDouble(row.unitsText),units>0,units<=20 else{return nil};item.unit_count=units;if let mass=match.serving_grams{item.grams=mass*units}};item.online_matches=nil;item.visual_per100=nil;item.visual_source=nil;item.visual_reference=nil;guard item.valid else{return nil};result.append(item)};guard !result.isEmpty,result.reduce(0,{$0+$1.grams})<=5000 else{return nil};return result
    }
    private var totals:Nutrition { (components ?? []).reduce(.zero){$0+$1.nutrition} }
    var body:some View {
        VStack(alignment:.leading,spacing:15){HStack{Text("Porzioni riconosciute").font(.system(size:25,weight:.bold));Spacer();Button("Indietro",action:onBack).foregroundColor(acid)}
            Text("Le quantità sono stime dalla foto: inserisci i grammi reali per aumentare la precisione.").foregroundColor(subtle).font(.system(size:13))
            if !rows.contains(where:{$0.component.selected_match?.basis=="serving"}) {
                ForgeCard { VStack(alignment:.leading,spacing:9) {
                    HStack { Image(systemName:"scalemass.fill").foregroundColor(acid);Text("Calibra il peso del piatto").font(.headline);Spacer() }
                    ForgeField(title:"Peso reale, senza piatto · g",value:$measuredTotal,numeric:true)
                    Button("Ricalcola senza AI"){recalibrate()}.buttonStyle(ForgeButtonStyle()).disabled(asDouble(measuredTotal)==nil)
                    if let applied=appliedTotal,let items=components,abs(items.reduce(0,{$0+$1.grams})-applied)<0.05 {
                        Label("Peso totale calibrato · \(pretty(applied)) g. Ripartizione stimata.",systemImage:"checkmark.circle.fill").font(.caption).foregroundColor(acid)
                    } else {Text("Ricalcola i grammi dei singoli ingredienti in proporzione, senza inviare di nuovo la foto.").font(.caption).foregroundColor(subtle)}
                }}
            }

            ForEach($rows){$row in VStack(alignment:.leading,spacing:8){HStack{Text(row.component.name).font(.system(size:17,weight:.semibold));Spacer();Button(role:.destructive){let id=row.id;rows.removeAll{$0.id==id}}label:{Image(systemName:"trash").foregroundColor(.red).frame(width:44,height:44)}.buttonStyle(.plain)}
                Text("Intervallo iniziale: \(pretty(row.component.low_grams,digits:0))–\(pretty(row.component.high_grams,digits:0)) g").font(.system(size:12)).foregroundColor(subtle);if let anchor=row.component.portion_anchor{Text(anchor).font(.system(size:12)).foregroundColor(acid)}
                if let matches=row.component.online_matches,!matches.isEmpty { Text("Corrispondenze online · verifica il prodotto").font(.system(size:12,weight:.semibold)).foregroundColor(acid)
                    ForEach(matches){match in Button{select(match,for:row.id)}label:{HStack{VStack(alignment:.leading,spacing:4){Text(match.name).font(.system(size:14,weight:.semibold));Text(match.source+" · \(pretty(match.nutrition.kcal,digits:0)) kcal / \(match.basis=="serving" ? "porzione":"100 g")").font(.system(size:12)).foregroundColor(subtle)};Spacer();Image(systemName:row.component.selected_match?.id==match.id ? "checkmark.circle.fill":"circle").foregroundColor(acid)}.frame(minHeight:44)}.buttonStyle(.plain)}
                }else if row.component.lookup_status=="not_found" || row.component.lookup_status=="unavailable" {Text("Nessun dato commerciale verificato: resta una stima.").font(.system(size:12)).foregroundColor(.orange)}
                if let match=row.component.selected_match,match.basis=="serving"{ForgeField(title:match.serving_units.map{$0>1 ? "Porzioni da \(pretty($0,digits:0)) pezzi":"Porzioni · pezzi"} ?? "Porzioni · pezzi",value:$row.unitsText,numeric:true);if match.serving_grams==nil{Text("Valori ufficiali per porzione; peso in grammi non dichiarato.").font(.system(size:12)).foregroundColor(subtle)}}else{ForgeField(title:"Porzione · g",value:$row.gramsText,numeric:true)}
                let n=row.component.selected_match?.basis=="serving" ? (row.component.selected_match?.nutrition.scaled(max(0,asDouble(row.unitsText) ?? 0)) ?? .zero):row.component.per100.scaled(max(0,asDouble(row.gramsText) ?? 0)/100)
                HStack{Text("\(pretty(n.kcal,digits:0)) kcal").fontWeight(.semibold).foregroundColor(acid);Spacer();Text(row.component.selected_match?.source ?? row.component.source).font(.system(size:12)).foregroundColor(subtle)}
                Text("P \(pretty(n.protein)) · C \(pretty(n.carbs)) · G \(pretty(n.fat)) g").font(.system(size:12)).foregroundColor(subtle);if row.component.source.hasPrefix("USDA"),!row.component.reference.isEmpty{Text(row.component.reference).font(.system(size:11)).foregroundColor(subtle)};if let match=row.component.selected_match,let url=URL(string:match.source_url){Link("Fonte nutrizionale",destination:url).font(.system(size:12)).foregroundColor(acid);Button("Usa la stima visiva invece"){clearMatch(for:row.id)}.font(.system(size:12)).foregroundColor(subtle)}
                            Button{editingRow=editingRow==row.id ? nil:row.id}label:{Label("Correggi ingrediente o macro",systemImage:"square.and.pencil").font(.footnote).foregroundColor(acid).frame(minHeight:44)}.buttonStyle(.plain)
                if editingRow==row.id { IngredientCorrection(component:row.component,onApply:{updated in let id=row.id;if let index=rows.firstIndex(where:{$0.id==id}){rows[index].component=updated;editingRow=nil}}).id(row.id) }
            }.padding(13).background(panel,in:RoundedRectangle(cornerRadius:15))}
            if rows.count<12{Button{addIngredient.toggle()}label:{Label(addIngredient ? "Chiudi ricerca":"Aggiungi ingrediente mancante",systemImage:addIngredient ? "xmark":"plus.circle").frame(minHeight:44)}.buttonStyle(ForgeButtonStyle());if addIngredient{TextField("Cerca alimento",text:$ingredientQuery).padding(10).background(panel,in:RoundedRectangle(cornerRadius:12));if !ingredientQuery.isEmpty{ForEach(Array(forgeFoods().filter{$0.name.localizedCaseInsensitiveContains(ingredientQuery)}.prefix(8))){food in ForgeRow(symbol:"plus.circle",title:food.name,subtitle:"\(pretty(food.value.kcal,digits:0)) kcal / 100 g"){let part=MealComponent(name:food.name,grams:100,low_grams:100,high_grams:100,per100:food.value,source:"Catalogo locale",reference:food.name);rows.append(ReviewRow(component:part,gramsText:"100"));ingredientQuery="";addIngredient=false}}};Button("Inserisci ingrediente manuale"){let name=ingredientQuery.trimmingCharacters(in:.whitespacesAndNewlines);let part=MealComponent(name:name.isEmpty ? "Nuovo ingrediente":String(name.prefix(80)),grams:100,low_grams:100,high_grams:100,per100:.zero,source:"Inserimento manuale",reference:"Valori da compilare");let row=ReviewRow(component:part,gramsText:"100");rows.append(row);editingRow=row.id;addIngredient=false;ingredientQuery=""}.foregroundColor(acid).frame(minHeight:44)}}
            if !proposal.notes.isEmpty{Text(proposal.notes).font(.system(size:13)).foregroundColor(subtle)}
            Divider().overlay(rule);Text("Totale ricalcolato").font(.system(size:20,weight:.semibold));if components != nil{Text("\(pretty(totals.kcal,digits:0)) kcal").font(.system(size:40,weight:.bold)).foregroundColor(acid);Text("Proteine \(pretty(totals.protein)) g · Carboidrati \(pretty(totals.carbs)) g · Grassi \(pretty(totals.fat)) g").foregroundColor(subtle).font(.system(size:13))}else{Text("Controlla le quantità per vedere il totale.").foregroundColor(.orange)};if let problem=problem{Text(problem).foregroundColor(.red)}
            SaveButton(text:"Verifica il pasto"){guard let items=components,totals.valid,totals.kcal<=6000 else{problem="Controlla le porzioni inserite.";return};let title=String(items.map(\.name).joined(separator:" + ").prefix(120));var m=Meal(date:day,name:title,grams:items.reduce(0){$0+$1.grams},estimated:true,components:items);m.nutrition=totals;onConfirm(m)}
        }
    }
    private func recalibrate(){
        guard !rows.contains(where:{$0.component.selected_match?.basis=="serving"}),let measured=asDouble(measuredTotal),
              let items=components,let adjusted=calibratedPortions(items.map(\.grams),measured:measured),adjusted.count==rows.count else{
            problem="Controlla peso e porzioni. Calibra solo ingredienti espressi in grammi.";return
        }
        for i in rows.indices{rows[i].gramsText=inputNumber(adjusted[i],digits:1)}
        appliedTotal=adjusted.reduce(0,+);problem=nil
    }
    private func clearMatch(for id:UUID){guard let i=rows.firstIndex(where:{$0.id==id}),let original=proposal.items.first(where:{$0.name==rows[i].component.name}) else{return};var restored=original;if let per100=original.visual_per100{restored.per100=per100};restored.source=original.visual_source ?? "Stima AI";restored.reference=original.visual_reference ?? original.name;restored.selected_match=nil;restored.unit_count=nil;rows[i].component=restored}
    private func select(_ match:NutritionMatch,for id:UUID){guard match.valid,let i=rows.firstIndex(where:{$0.id==id}) else{return};rows[i].component.selected_match=match;rows[i].component.source=match.source;rows[i].component.reference=match.name;if match.basis=="100g"{rows[i].component.per100=match.nutrition;rows[i].component.unit_count=nil}else{rows[i].unitsText=inputNumber((rows[i].component.suggested_units ?? 1)/max(1,match.serving_units ?? 1),digits:2);rows[i].component.unit_count=asDouble(rows[i].unitsText)}}

}

@MainActor private struct IngredientCorrection:View {
    let component:MealComponent;let onApply:(MealComponent)->Void
    @State private var name:String;@State private var kcal:String;@State private var protein:String;@State private var carbs:String;@State private var fat:String;@State private var error:String?=nil
    init(component:MealComponent,onApply:@escaping(MealComponent)->Void){self.component=component;self.onApply=onApply;_name=State(initialValue:component.name);_kcal=State(initialValue:inputNumber(component.per100.kcal));_protein=State(initialValue:inputNumber(component.per100.protein));_carbs=State(initialValue:inputNumber(component.per100.carbs));_fat=State(initialValue:inputNumber(component.per100.fat))}
    var body:some View{VStack(alignment:.leading,spacing:10){ForgeField(title:"Nome ingrediente",value:$name);Text("Valori per 100 g · usa l'etichetta se disponibile").font(.caption).foregroundColor(subtle);NutritionFields(kcal:$kcal,protein:$protein,carbs:$carbs,fat:$fat);if let error=error{Text(error).foregroundColor(.orange).font(.caption)};Button("Applica correzione"){guard let values=readNutrition(kcal,protein,carbs,fat) else{error="Valori numerici non validi";return};var copy=component;copy.name=name.trimmingCharacters(in:.whitespacesAndNewlines);copy.per100=values;copy.source="Corretto manualmente";copy.reference="Valori inseriti dall’utente";copy.selected_match=nil;copy.unit_count=nil;copy.online_matches=nil;copy.portion_anchor=nil;guard copy.valid else{error="Controlla quantità e valori per 100 g.";return};onApply(copy)}.buttonStyle(ForgeButtonStyle())}.padding(10).background(obsidian,in:RoundedRectangle(cornerRadius:12))}
}
