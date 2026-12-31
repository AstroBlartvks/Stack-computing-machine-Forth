"""Run from project root with python -m test.models.check_sdcard."""
from pathlib import Path
from tempfile import TemporaryDirectory
from .sdcard import SDCard, crc7, crc_hqx


def check(path):
    card = SDCard(path, writable=True)
    x = card.transfer

    def cmd(n, arg=0, bad=0):
        p = bytes([64+n])+arg.to_bytes(4,"big")
        for b in p+bytes([crc7(p)^bad]):
            x(b)
        x(255)
        return x(255)

    def recv(size):
        for _ in range(10):
            if x(255)==254:
                break
        else:
            raise AssertionError("no packet")
        data = bytes(x(255) for _ in range(size))
        assert x(255)*256+x(255)==crc_hqx(data,0)
        return data

    assert cmd(0)==255
    for _ in range(80):
        card.step(1,1,1)
        card.step(1,0,1)
    assert cmd(0)==1
    assert cmd(8,0x1aa,2)==9
    assert cmd(55)==1
    card.deselect()
    assert cmd(41,1<<30)==0
    assert cmd(9)==0
    csd=recv(16)
    assert crc7(csd[:15])==csd[15]
    assert int.from_bytes(csd[7:10],"big")==1
    assert cmd(17,2048)==32
    assert cmd(59,1)==0
    assert cmd(24,7)==0
    x(254)
    for b in bytes(512)+b'\x00\x01':
        x(b)
    assert x(255)==11
    for _ in range(4):
        x(255)
    assert cmd(25,7)==0
    for i in [3,4]:
        x(252)
        block = bytes([i])*512
        for b in block+crc_hqx(block,0).to_bytes(2,"big"):
            x(b)
        assert x(255)==5
        for _ in range(4):
            assert x(255)==0
    x(253)
    for _ in range(4):
        x(255)
    assert cmd(18,7)==0
    for i in [3,4]:
        assert recv(512)==bytes([i])*512
    assert cmd(12)==0
    assert x(255)==0 and x(255)==255
    assert cmd(17,7)==0 and recv(512)==bytes([3])*512


if __name__ == "__main__":
    with TemporaryDirectory() as tmp:
        img = Path(tmp)/"disk.img"
        img.write_bytes(bytes(1048576))
        check(img)
        print("PASS SDCard")
