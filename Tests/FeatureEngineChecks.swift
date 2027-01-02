import Foundation
@main struct FeatureEngineChecks {
    static func main() throws {
        let field=ForgeFeatureField(id:"amount",label:"Quantità",kind:.number,minimum:0,maximum:1000,step:5,initial:50)
        let calc=ForgeRule(instructions:[.init(op:.metric,key:"kcalRemaining"),.init(op:.input,key:"amount"),.init(op:.subtract)])
        let conditional=ForgeRule(instructions:[.init(op:.input,key:"amount"),.init(op:.constant,value:0),.init(op:.greater)])
        let page=ForgeFeaturePage(id:"plan",title:"Pianifica",fields:[field],blocks:[
            .init(id:"input",kind:.field,field:"amount"),
            .init(id:"out",kind:.result,title:"Rimanenti",unit:"kcal",rule:calc,visibleWhen:conditional),
            .init(id:"save",kind:.button,title:"Salva",action:.save),
            .init(id:"go",kind:.button,title:"Ricetta",action:.recipe)
        ])
        let pack=ForgeFeaturePack(pages:[page])
        precondition(pack.valid)
        let raw=try JSONEncoder().encode(pack),decoded=try JSONDecoder().decode(ForgeFeaturePack.self,from:raw)
        precondition(decoded.valid)
        precondition(calc.evaluate(inputs:["amount":120],metrics:["kcalRemaining":800])==680)
        precondition(conditional.evaluate(inputs:["amount":120],metrics:[:])==1)
        precondition(conditional.evaluate(inputs:["amount":0],metrics:[:])==0)
        precondition(field.sanitized(9000)==1000 && field.sanitized(-30)==0)
        let choose=ForgeRule(instructions:[.init(op:.constant,value:0),.init(op:.constant,value:1),.init(op:.constant,value:2),.init(op:.choose)])
        precondition(choose.evaluate(inputs:[:],metrics:[:])==2)
        print("PASS: new screen, numeric input, condition, calculations, local-save and existing native action declarations")
        let invalid=[ForgeRule(instructions:[.init(op:.add)]),
                     ForgeRule(instructions:[.init(op:.metric,key:"password")]),
                     ForgeRule(instructions:[.init(op:.input,key:"unknown")]),
                     ForgeRule(instructions:Array(repeating:.init(op:.constant,value:1),count:100)),
                     ForgeRule(instructions:[.init(op:.constant,value:Double.infinity)])]
        for r in invalid{precondition(!r.validate(inputs:["amount"]))}
        let divide=ForgeRule(instructions:[.init(op:.constant,value:1),.init(op:.constant,value:0),.init(op:.divide)])
        precondition(divide.evaluate(inputs:[:],metrics:[:])==nil)
        let unknown=ForgeFeaturePage(id:"unknown",title:"Unknown",fields:[],blocks:[.init(id:"link",kind:.link,title:"Link",destination:"missing")])
        precondition(!ForgeFeaturePack(pages:[unknown]).valid)
        precondition(!ForgeFeaturePack(pages:[page,page]).valid)
        let unsafe=ForgeFeaturePage(id:"bad",title:"Bad",fields:[field],blocks:[.init(id:"set",kind:.button,title:"Set",field:"unknown",rule:calc,action:.set)])
        precondition(!ForgeFeaturePack(pages:[unsafe]).valid)
        print("PASS: rejected unknown data, invalid stack, oversized program, infinite math, divide-by-zero, invalid routes, duplicate pages and invalid writes")
    }
}
