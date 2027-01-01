import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/models.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/data/ubus_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('failed active endpoint edit retains entire original profile and client', () async {
    final client=UbusClient(postOverride: (uri,body) async {
      final j=jsonDecode(body);
      if(uri.host=='wrong-router.invalid') throw const SocketException('controlled failure');
      final params=j['params'] as List;
      return jsonEncode({'id':j['id'],'result':[0,
        if(params[1]=='session' && params[2]=='login') {'ubus_rpc_session':'test-only-session'} else <String,dynamic>{}]});
    });
    await client.login(baseUrl:'http://10.0.0.1', username:'root',password:'fixture');
    final store=RouterStore(client:client,prefs:PrefsStore.inMemory());
    addTearDown(store.dispose);
    const original=RouterProfile(id:'fixture',name:'A',host:'10.0.0.1',username:'root',password:'fixture');
    store.routerProfiles=[original];
    store.activeProfileId=original.id;
    store.host=original.normalizedBaseUrl;
    store.loggedIn=true;
    final res=await store.switchRouterProfile(original.copyWith(host:'wrong-router.invalid'));
    expect(res.ok,isFalse);
    expect(store.client.baseUrl,'http://10.0.0.1');
    expect(store.host,'http://10.0.0.1');
    expect(store.terminalProfile.sshHost,'10.0.0.1');
    expect(store.activeProfile!.host,'10.0.0.1');
  });
 test('pending router switch cannot reauthenticate after explicit logout', () async {
   final pending=Completer<void>(); final entered=Completer<void>();
   final client=UbusClient(postOverride:(uri,body) async {
     final j=jsonDecode(body) as Map; final params=j['params'] as List;
     if(uri.host=='10.0.0.2' && params[1]=='session' && params[2]=='login') {
       if(!entered.isCompleted) entered.complete(); await pending.future;
     }
     return jsonEncode({'id':j['id'],'result':[0,
      if(params[1]=='session' && params[2]=='login') {'ubus_rpc_session':'fixture-session'}
      else if(params[1]=='maofan' && params[2]=='snapshot') {'board':{'hostname':uri.host},'uptime':10,'time':20}
      else <String,dynamic>{}]});
   });
   await client.login(baseUrl:'http://10.0.0.1',username:'root',password:'fixture');
   final store=RouterStore(client:client,prefs:PrefsStore.inMemory());
   addTearDown(store.dispose);
   const a=RouterProfile(id:'fixture-a',name:'A',host:'10.0.0.1',username:'root',password:'fixture');
   const b=RouterProfile(id:'fixture-b',name:'B',host:'10.0.0.2',username:'root',password:'fixture');
   store.routerProfiles=[a,b]; store.activeProfileId=a.id; store.host=a.normalizedBaseUrl; store.loggedIn=true;
   final start=store.switchRouterProfile(b);
   await entered.future;
   await store.logout();
   expect(store.loggedIn,isFalse);
   pending.complete();
   final result=await start;
   expect(result.ok,isFalse);
   expect(store.loggedIn,isFalse);
   expect(store.activeProfileId,a.id);
   store.stopPolling();
 });

  test('ABI selection prefers exact native compatible package, not first APK', () {
    final json={'tag_name':'1.7.3.270101.1','assets':[
      {'name':'MyWRT-x86_64.apk','browser_download_url':'https://example.org/x86_64.apk'},
      {'name':'MyWRT-arm64-v8a.apk','browser_download_url':'https://example.org/arm64.apk'},
      {'name':'MyWRT-armeabi-v7a.apk','browser_download_url':'https://example.org/arm.apk'},
    ]};
    expect(AppReleaseInfo.fromGithubJson(json,supportedAbis:['arm64-v8a','armeabi-v7a'])!.apkDownloadUrl,'https://example.org/arm64.apk');
    expect(AppReleaseInfo.fromGithubJson(json,supportedAbis:[])!.apkDownloadUrl,isNull);
  });
  test('unbound TLS/SSH host pin cannot poison a saved endpoint',() {
    final store=RouterStore(prefs:PrefsStore.inMemory());
    addTearDown(store.dispose);
    const a=RouterProfile(id:'a',name:'A',host:'10.0.0.1');
    store.routerProfiles=[a];
    store.activeProfileId=a.id;
    store.loggedIn=true;
    store.pinProfileTlsFingerprint(a.id,'bad',expectedBaseUrl:'https://10.0.0.2');
    store.pinProfileSshHostKey(a.copyWith(host:'10.0.0.2'),'bad');
    expect(store.activeProfile!.tlsCertSha256,isEmpty);
    expect(store.activeProfile!.sshHostKeySha256,isEmpty);
  });
  test('firewall oneshot actual nft status marks running without resident process',() async {
    final c=UbusClient(postOverride:(uri,body) async {
      final j=jsonDecode(body) as Map; final p=j['params'] as List;
      return jsonEncode({'id':j['id'],'result':[0,
        if(p[1]=='session' && p[2]=='login') {'ubus_rpc_session':'fixture'}
        else if(p[1]=='rc') {'firewall':{'enabled':true,'running':false}}
        else if(p[1]=='file') {'code':0,'stdout':'__MYWRT_FW4__\ntable inet fw4'}
        else <String,dynamic>{}]});
    });
    await c.login(baseUrl:'http://10.0.0.1',username:'root',password:'fixture');
    addTearDown(c.dispose);
    final fw=(await c.fetchServices()).single;
    expect(fw.statusKnown,isTrue);
    expect(fw.running,isTrue);
  });

  test('overlapping profile switches only accept newest intent', () async {
    final pending=Completer<void>(), entered=Completer<void>();
    final transport=UbusClient(postOverride:(uri,body) async {
      final j=jsonDecode(body) as Map; final p=j['params'] as List;
      if(uri.host=='10.0.0.2' && p[1]=='session' && p[2]=='login') {
        if(!entered.isCompleted) entered.complete();
        await pending.future;
      }
      return jsonEncode({'id':j['id'],'result':[0,
        if(p[1]=='session' && p[2]=='login') {'ubus_rpc_session':'fixture'}
        else if(p[1]=='maofan' && p[2]=='snapshot') {'board':{'model':'Fixture'},'uptime':10,'time':20}
        else <String,dynamic>{}]});
    });
    await transport.login(baseUrl:'http://10.0.0.1',username:'root',password:'fixture');
    final store=RouterStore(client:transport,prefs:PrefsStore.inMemory());
    addTearDown(store.dispose);
    const a=RouterProfile(id:'a',name:'A',host:'10.0.0.1');
    const b=RouterProfile(id:'b',name:'B',host:'10.0.0.2');
    const c=RouterProfile(id:'c',name:'C',host:'10.0.0.3');
    store.routerProfiles=[a,b,c]; store.activeProfileId=a.id; store.host=a.normalizedBaseUrl; store.loggedIn=true;
    final oldSwitch=store.switchRouterProfile(b);
    await entered.future;
    expect((await store.switchRouterProfile(c)).ok,true);
    pending.complete();
    expect((await oldSwitch).ok,false);
    expect(store.client.baseUrl,c.normalizedBaseUrl);
    expect(store.host,c.normalizedBaseUrl);
    expect(store.activeProfileId,c.id);
    store.stopPolling();
  });
  test('failed secure migration preserves legacy credentials for recovery', () async {
    final prefs=_UnwritableSecrets();
    await prefs.setBool('remember',false);
    const p=RouterProfile(id:'a',name:'A',host:'10.0.0.1',password:'fixture-secret');
    await prefs.setString('routerProfilesJson',jsonEncode([p.toJson()]));
    final store=RouterStore(prefs:prefs);
    addTearDown(store.dispose);
    await store.init();
    await Future<void>.delayed(Duration.zero);
    expect(prefs.getString('routerProfilesJson'),contains('fixture-secret'));
  });
  test('custom fw3 without explicit evidence stays unknown; fw4 missing is known stopped', () async {
    var output = '__MYWRT_FW3__\n-P INPUT ACCEPT\n-P FORWARD ACCEPT\n-P OUTPUT ACCEPT';
    final c=UbusClient(postOverride:(uri,body) async {
      final j=jsonDecode(body) as Map; final p=j['params'] as List;
      return jsonEncode({'id':j['id'],'result':[0,
        if(p[1]=='session' && p[2]=='login') {'ubus_rpc_session':'fixture'}
        else if(p[1]=='rc') {'firewall':{'enabled':true,'running':false}}
        else if(p[1]=='file') {'code':0,'stdout':output}
        else <String,dynamic>{}]});
    });
    await c.login(baseUrl:'http://10.0.0.1',username:'root',password:'fixture');
    addTearDown(c.dispose);
    expect((await c.fetchServices()).single.statusKnown,false);
    output='__MYWRT_FW4__\ntable inet another_table';
    final fw=(await c.fetchServices()).single;
    expect(fw.statusKnown,true);
    expect(fw.running,false);
  });

}
class _UnwritableSecrets extends PrefsStore {
  _UnwritableSecrets():super.inMemory();
  @override Future<bool> setSecretVerified(String key,String value) async => false;
}
