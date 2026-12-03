# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
"""Validate offline GUI resources before building distributable packages."""
from pathlib import Path
import argparse,json,re

LOCALES={'en-US','en-GB','bg-BG','hr-HR','cs-CZ','da-DK','nl-NL','et-EE','fi-FI','de-DE','el-GR','hu-HU','ga-IE','fr-FR','it-IT','lv-LV','lt-LT','mt-MT','pl-PL','pt-PT','ro-RO','sk-SK','sl-SI','es-ES','sv-SE','ru-RU','uk-UA'}

def read(path):
    def unique(pairs):
        result={}
        for key,value in pairs:
            if key in result:raise ValueError('Duplicate JSON key: '+key)
            result[key]=value
        return result
    return json.loads(path.read_text(encoding='utf-8-sig'),object_pairs_hook=unique)

def validate(gui):
    root=gui/'Locales';catalog=read(root/'catalog.json');messages=read(root/'messages.json')['messages']
    codes=[entry['code'] for entry in catalog['languages']]
    assert len(codes)==27 and set(codes)==LOCALES,'Wrong language set'
    assert catalog['default']=='en-US','Default language changed'
    originals={row['id']:row for row in messages}
    assert len(originals)==len(messages),'Duplicate resource identity'
    for code in codes:
        data=read(root/(code+'.json'));strings=data['strings']
        assert data['locale']==code and set(strings)==set(originals),'Incomplete locale: '+code
        for key,text in strings.items():
            source=originals[key]['english']
            assert isinstance(text,str) and text.strip(),(code,key,'empty resource')
            assert '\ufffd' not in text and '???' not in text and 'VRGTOKEN' not in text and 'ZXQ' not in text,(code,key,'damaged text')
            assert re.findall(r'\{[^{}]+\}',source)==re.findall(r'\{[^{}]+\}',text),(code,key,'format placeholders')
            for pattern in re.findall(r'\*\.[a-z0-9;.*]+',source):assert pattern in text,(code,key,'file filter')
            for token in re.findall(r'virage-print\.exe|VirageRIP\.exe|Build-Windows\.ps1|-VerifyTiff|USBPRINT|\.quad|\.tcp|\.tiragecurves',source):
                assert token in text,(code,key,'technical identifier')
            if source.endswith(' '):assert text.endswith(' '),(code,key,'dynamic suffix boundary')
    return {'locales':len(codes),'messages_per_locale':len(messages),'resources':len(codes)*len(messages)}

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--gui',type=Path,required=True)
    print(json.dumps(validate(p.parse_args().gui)))
