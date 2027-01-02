import base64, copy, hashlib, json, pathlib, sys, unittest
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/'UpdateDocs'))
import publish_feed as f
class FeedChecks(unittest.TestCase):
    def pack(self):
        return dict(schema=2,catalogVersion=2,minimumAppBuild=82,latestAppBuild=82,foods=[],releaseNotes="Test",runtime=copy.deepcopy(f.DEFAULT),media=[])
    def test_roundtrip(self):
        p=self.pack();p['runtime']['homeOrder'].reverse()
        envelope=json.loads(f.encode(p,1));raw=base64.b64decode(envelope['payload'])
        self.assertEqual(json.loads(raw),p);self.assertEqual(base64.b64decode(envelope['sha256']),hashlib.sha256(raw).digest())
    def test_replay(self):
        with self.assertRaises(ValueError):f.encode(self.pack(),2)
    def test_invalid_runtime(self):
        for key,value in [('homeOrder',['energy']*4),('mealOrder',['day']),('moneyOrder',[]),('navOrder',['today']*5),('headerSize',300),('weightStep',100),('recipeServings',0),('recipeAction','https://bad.invalid')]:
            p=self.pack();p['runtime'][key]=value
            with self.assertRaises(ValueError,msg=key):f.encode(p,1)
    def test_unknown_fields_and_secret(self):
        p=self.pack();p['runtime']['execute']='foo'
        with self.assertRaises(ValueError):f.encode(p,1)
        p=self.pack();p['releaseNotes']='gsk_'+'a'*35
        with self.assertRaises(ValueError):f.encode(p,1)
    def test_bad_media(self):
        p=self.pack();p['media']=[{'asset':'../../x','gif':'AAAA'}]
        with self.assertRaises(ValueError):f.encode(p,1)
    def test_feature_screen(self):
        p=self.pack()
        p['schema']=3
        p['features']={'pages':[{'id':'calc','title':'Calcolo','fields':[{'id':'x','label':'Numero','kind':'number','minimum':0,'maximum':100,'step':1,'initial':10}],'blocks':[{'id':'result','kind':'result','title':'Risultato','rule':{'instructions':[{'op':'input','key':'x'},{'op':'constant','value':2},{'op':'multiply'}]}}]}]}
        envelope=json.loads(f.encode(p,1))
        self.assertEqual(json.loads(base64.b64decode(envelope['payload'])),p)
        bad=copy.deepcopy(p);bad['features']['pages'][0]['blocks'][0]['rule']['instructions'][0]={'op':'metric','key':'password'}
        with self.assertRaises(ValueError):f.encode(bad,1)
        bad=copy.deepcopy(p);bad['features']['pages'][0]['blocks'][0]['rule']['instructions']=[{'op':'divide'}]
        with self.assertRaises(ValueError):f.encode(bad,1)
if __name__=='__main__':unittest.main()
