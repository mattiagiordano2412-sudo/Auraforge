import Foundation
@main struct BusinessApifyChecks {
    static func main()throws {
        func data(_ object:Any)throws->Data{try JSONSerialization.data(withJSONObject:object)}
        func fails(_ f:()throws->Void){do{try f();fatalError("Must reject")}catch{}}
        let key="apify_api_"+String(repeating:"x",count:40)
        let short=URL(string:"https://vm.tiktok.com/YN36KRxSU/")!
        let request=try BusinessApify.runRequest(source:short,key:key)
        precondition(request.url?.host=="api.apify.com")
        precondition(request.url?.query?.contains("maxTotalChargeUsd=0.020")==true)
        precondition(request.url?.absoluteString.contains(key)==false)
        let body=try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
        precondition(body["urls"] as? [String]==[short.absoluteString] && body["analyze"] as? Bool==false && body["describeVideo"] as? Bool==true && body["maxVideos"] as? Int==1)
        let plan=try data(["data":["isPaying":false,"plan":["tier":"FREE","monthlyBasePriceUsd":0,"monthlyUsageCreditsUsd":5,"isPayingCustomer":false]]])
        func limits(_ used:Double)throws->Data{try data(["data":["limits":["maxMonthlyUsageUsd":5],"current":["monthlyUsageUsd":used]]])}
        try BusinessApify.freeCapacity(planData:plan,limitData:limits(1))
        fails{try BusinessApify.freeCapacity(planData:plan,limitData:limits(4.99))}
        fails{try BusinessApify.freeCapacity(planData:data(["data":["plan":["tier":"STARTER","monthlyBasePriceUsd":19,"monthlyUsageCreditsUsd":19]]]),limitData:limits(0))}
        let shortID=try BusinessApify.decodeOEmbedID(data(["provider_name":"TikTok","type":"video","embed_product_id":"1234567890123456789"]))
        precondition(shortID=="1234567890123456789")
        let fixture:[String:Any]=["url":"https://www.tiktok.com/@demo/video/1234567890123456789","platform":"tiktok","status":"ok","durationSec":30,"transcript":"Acquisto e rivendo a prezzo maggiore.","videoDescription":["status":"ok","framesRead":2],"scenes":[["startSec":0,"endSec":12,"description":"Schermata con conto delle spese","onScreenText":"25 €"],["startSec":12,"endSec":30,"description":"Confronto fra due offerte","onScreenText":"10 €"]]]
        let evidence=try BusinessApify.decode(data([fixture]),expectedID:shortID)
        let input=evidence.applying(to:BusinessInput(link:short.absoluteString))
        precondition(input.valid && input.hasContent && input.evidenceLabel.contains("2 fotogrammi") && input.visualEvidence.contains("conto delle spese") && input.payload["scene_video_campionate"]==input.visualEvidence)
        fails{_ = try BusinessApify.decode(data([fixture]),expectedID:"999999")}
        var incomplete=fixture;incomplete["scenes"]=[]
        fails{_ = try BusinessApify.decode(data([incomplete]),expectedID:shortID)}
        var caption=fixture;caption["status"]="caption_only"
        fails{_ = try BusinessApify.decode(data([caption]),expectedID:shortID)}
        var silent=fixture;silent["status"]="no_speech";silent["transcript"]=""
        let noSpeech=try BusinessApify.decode(data([silent]),expectedID:shortID)
        precondition(noSpeech.transcript.isEmpty && !noSpeech.visual.isEmpty)
        print("Apify contract fixtures passed: identity, visual evidence, free-plan gate, cost cap, blocked/incomplete responses")
    }
}
