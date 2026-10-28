# Rock-type model training data

`RockTypeClassifier.mlmodel` was trained with `train_rock_classifier.swift` on the 12 catalog
rock types from the Hugging Face dataset [udayl/rocks](https://huggingface.co/datasets/udayl/rocks)
(`igneous-metamorphic-sedimentary-rocks-and-minerals.zip`, MIT license per the dataset page).

- Folders used: granite, basalt + olivine basalt (as Basalt), limestone, sandstone, obsidian, marble,
  slate, gneiss, quartzite, shale (mudstone), pumice, schists (as Schist).
- Validation accuracy on that split: about 66% across 12 classes. Gneiss, Marble, Quartzite,
  Sandstone and Shale have under 50 photos each, so adding more would help most.
