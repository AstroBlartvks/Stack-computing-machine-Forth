"""Build the extension package and its source archive using only Python 3."""
import json
from pathlib import Path
from xml.sax.saxutils import escape
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo

root = Path(__file__).resolve().parents[1]
dist = root / 'dist'
dist.mkdir(exist_ok=True)
package = json.loads((root / 'package.json').read_text(encoding="utf-8"))
stem = package["name"] + "-" + package["version"]
manifest = f"""<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
  <Metadata>
    <Identity Language="en-US" Id="{package['name']}" Version="{package['version']}" Publisher="{package['publisher']}"/>
    <DisplayName>{escape(package['displayName'])}</DisplayName>
    <Description>{escape(package['description'])}</Description>
    <Categories>Programming Languages</Categories>
    <Properties><Property Id="Microsoft.VisualStudio.Code.Engine" Value="{package['engines']['vscode']}"/></Properties>
  </Metadata>
  <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation>
  <Dependencies/>
  <Assets>
    <Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/>
    <Asset Type="Microsoft.VisualStudio.Services.Content.Details" Path="extension/README.md" Addressable="true"/>
  </Assets>
</PackageManifest>"""
types = """<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="json" ContentType="application/json"/>
  <Default Extension="js" ContentType="application/javascript"/>
  <Default Extension="md" ContentType="text/markdown"/>
  <Default Extension="vsixmanifest" ContentType="text/xml"/>
</Types>"""
def write(archive, name, data):
    entry = ZipInfo(name, (2026, 12, 27, 0, 0, 0))
    entry.compress_type = ZIP_DEFLATED
    entry.external_attr = 0o100644 << 16
    archive.writestr(entry, data)

files = sorted([*root.glob('*.js'), *root.glob('*.json'),*root.glob('*.md'),*root.glob('syntaxes/*.json')])
with ZipFile(dist/(stem+'.vsix'), 'w') as archive:
    write(archive, '[Content_Types].xml', types)
    write(archive, 'extension.vsixmanifest', manifest)
    for f in files:
        write(archive,'extension/'+f.relative_to(root).as_posix(),f.read_bytes())
with ZipFile(dist/(stem+'-source.zip'), 'w') as archive:
    for f in files+sorted([*root.glob('test/*.js'),*root.glob('examples/*.fth'),root/'.vscode/launch.json',root/'.vscode/settings.json', Path(__file__).resolve()]):
        write(archive,package['name']+'/'+f.relative_to(root).as_posix(),f.read_bytes())
print(dist / (stem+'.vsix'))
print(dist / (stem+'-source.zip'))
