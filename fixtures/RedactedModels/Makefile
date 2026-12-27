# Makefile — RedactedModels
# Needs a Mac with Swift 6 (the Command Line Tools are enough); no Xcode project or secure-keys.
#
#   make redaction-check   Build and run the models, and check no sensitive value is printed
#   make run               Build and run them
#   make clean             Delete .build

.PHONY: redaction-check run clean

redaction-check:
	scripts/redaction-check

run:
	swift run -c release RedactedModels

clean:
	rm -rf .build
