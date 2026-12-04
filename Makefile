.PHONY: app run clean

app:
	./Scripts/make-app.sh

run: app
	open build/md-editor.app

clean:
	rm -rf build .build
