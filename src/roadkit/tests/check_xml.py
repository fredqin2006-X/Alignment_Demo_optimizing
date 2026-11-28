import sys
from xml.etree import ElementTree

root = ElementTree.parse(sys.argv[1]).getroot()
assert root.tag == "lanes"
sections = root.findall("laneSection")
assert len(sections) == 4
assert [float(section.attrib["s"]) for section in sections] == [0, 355, 455, 600]
assert [lane.attrib["id"] for lane in sections[1].findall("right/lane")] == ["-1", "-2", "-3", "-4", "-5"]
auxiliary = sections[1].find("right/lane[@id='-4']")
assert auxiliary.find("link/predecessor") is None
assert auxiliary.find("link/successor").attrib["id"] == "-4"
assert float(auxiliary.find("width").attrib["a"]) == 0
assert float(auxiliary.find("width").attrib["b"]) == 0.0375
assert sections[0].find("right/lane[@id='-4']/link/successor").attrib["id"] == "-5"
assert sections[2].find("right/lane[@id='-4']/link/successor") is None
