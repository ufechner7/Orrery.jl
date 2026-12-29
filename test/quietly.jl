"Run `action` without showing what it prints, and return that as text."
function quietly(action)
    mktemp() do _, io
        # On a terminal, `display` does not follow `redirect_stdout`, so it needs a display of its own.
        screen = TextDisplay(io)
        pushdisplay(screen)
        try
            redirect_stdout(action, io)
        finally
            popdisplay(screen)
        end
        flush(io)
        seekstart(io)
        return read(io, String)
    end
end
