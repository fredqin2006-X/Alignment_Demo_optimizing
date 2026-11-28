import sys
from xml.etree import ElementTree

root = ElementTree.parse(sys.argv[1]).getroot()
assert root.tag == "lanes"
sections = root.findall("laneSection")
assert len(sections) == 3
assert [float(section.attrib["s"]) for section in sections] == [0, 300, 487.5]
assert [lane.attrib["id"] for lane in sections[1].findall("right/lane")] == ["-1", "-2", "-3", "-4"]
assert "successor" not in {child.tag for child in sections[1].find("right/lane[@id='-3']/link")}
assert sections[1].find("right/lane[@id='-4']/link/successor").attrib["id"] == "-3"
assert float(sections[1].find("right/lane[@id='-3']/width").attrib["b"]) == -0.02
