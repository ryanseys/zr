# frozen_string_literal: true

# Derived from the C half of ruby's openssl gem (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# ossl.c: the OpenSSL module, its versions and errors, and the helpers
# every other file shares (the Ossl module: ossl_raise and its kin, the
# PEM password callback, to_der).
module OpenSSL
  Lib.attach_all(
    OPENSSL_init_ssl: [%i[uint64 pointer], :int],
    OpenSSL_version: [%i[int], :string],
    OpenSSL_version_num: [[], :ulong],
    CRYPTO_memcmp: [%i[buffer buffer size_t], :int],
    CRYPTO_free: [%i[pointer string int], :void],
    ERR_get_error: [[], :ulong],
    ERR_peek_last_error: [[], :ulong],
    ERR_get_error_all: [%i[buffer buffer buffer buffer buffer], :ulong],
    ERR_peek_last_error_all: [%i[buffer buffer buffer buffer buffer], :ulong],
    ERR_reason_error_string: [%i[ulong], :string],
    ERR_lib_error_string: [%i[ulong], :string],
    ERR_error_string: [%i[ulong pointer], :string],
    ERR_clear_error: [[], :void],
    ERR_peek_error: [[], :ulong],
    ERR_new: [[], :void],
    ERR_set_debug: [%i[string int string], :void],
    ERR_set_error: [%i[int int pointer], :void],
    ERR_set_error_data: [%i[pointer int], :void],
    OSSL_ERR_STATE_new: [[], :pointer],
    OSSL_ERR_STATE_save: [%i[pointer], :void],
    OSSL_ERR_STATE_restore: [%i[pointer], :void],
    OSSL_ERR_STATE_free: [%i[pointer], :void],
    CRYPTO_strdup: [%i[string string int], :pointer],
    EVP_default_properties_is_fips_enabled: [%i[pointer], :int],
    EVP_default_properties_enable_fips: [%i[pointer int], :int],
    PEM_def_callback: [%i[pointer int int pointer], :int],
    OBJ_NAME_do_all_sorted: [%i[int pointer pointer], :void]
  )

  module Lib
    ERR_SYSTEM_FLAG = 0x8000_0000 # err.h
    ERR_REASON_MASK = 0x7FFFFF

    # ERR_GET_REASON (err.h).
    def self.ERR_GET_REASON(code) = code & ERR_SYSTEM_FLAG == 0 ? code & ERR_REASON_MASK : code & 0x7fff_ffff

    # ERR_GET_LIB (err.h).
    def self.ERR_GET_LIB(code) = code & ERR_SYSTEM_FLAG == 0 ? (code >> 23) & 0xff : 2

    OPENSSL_VERSION = 0 # crypto.h
    ERR_TXT_MALLOCED = 0x01 # err.h
    ERR_TXT_STRING = 0x02
    PEM_BUFSIZE = 1024 # pem.h

    # OPENSSL_free (crypto.h).
    def self.OPENSSL_free(address) = CRYPTO_free(address, "", 0)
  end

  raise RuntimeError, "OPENSSL_init_ssl" if Lib.OPENSSL_init_ssl(0, nil).zero?

  VERSION_TEXT = Lib.OpenSSL_version(Lib::OPENSSL_VERSION).b.freeze
  private_constant :VERSION_TEXT

  # The library that the port runs on. The headers that the C extension
  # was built against, OPENSSL_VERSION and OPENSSL_VERSION_NUMBER, are
  # ruby's, and come with the generated constants.
  OPENSSL_LIBRARY_VERSION = VERSION_TEXT
  OPENSSL_FIPS = true

  def self.fixed_length_secure_compare(str1, str2)
    str1 = Ossl.string_value(str1)
    str2 = Ossl.string_value(str2)
    raise Ossl.error(ArgumentError, "inputs must be of equal length") if str1.bytesize != str2.bytesize

    Lib.CRYPTO_memcmp(str1, str2, str1.bytesize).zero?
  end

  module_function

  def fips_mode = !Lib.EVP_default_properties_is_fips_enabled(nil).zero?

  def fips_mode=(enabled)
    if enabled
      raise Ossl.error(OpenSSLError, "Turning on FIPS mode failed") if Lib.EVP_default_properties_enable_fips(nil, 1).zero?
    elsif Lib.EVP_default_properties_enable_fips(nil, 0).zero?
      raise Ossl.error(OpenSSLError, "Turning off FIPS mode failed")
    end
    enabled
  end

  # Generic error class for OpenSSL. All error classes in this library
  # inherit from this class.
  class OpenSSLError < StandardError
    # The OpenSSL error queue's entries when the exception was raised,
    # oldest first.
    def errors = instance_variable_get(:@errors)

    ruby2_keywords def detailed_message(*args)
      text = super
      errors = instance_variable_get(:@errors)
      return text unless errors.is_a?(Array)

      text = +text
      text << "\nOpenSSL error queue reported #{errors.size} errors:"
      errors.each { |error| text << "\n#{error}" }
      text
    end
  end

  def debug = Ossl.debug

  def debug=(value)
    Ossl.debug = value ? true : false
    value
  end

  # The errors left in OpenSSL's queue, which it empties.
  def errors
    errors = []
    until (code = Lib.ERR_get_error).zero?
      errors << Lib.ERR_error_string(code, nil).force_encoding(Encoding::US_ASCII)
    end
    errors
  end

  # The helpers of ossl.c that the other files share.
  module Ossl
    class << self
      # A static of ossl's C: hidden state of the module, which code in
      # any Ractor reads and writes as C does its statics, so no instance
      # variable of a module made by the main Ractor is read elsewhere.
      def static(key)
        Native.hidden_get(Ossl, key) || yield.tap { |value| Native.hidden_set(Ossl, key, value) }
      end

      # The next number of the counter `key`, from 1.
      def next_id(key)
        id = (Native.hidden_get(Ossl, key) || 0) + 1
        Native.hidden_set(Ossl, key, id)
        id
      end

      # dOSSL: whether the error queue's entries are written to stderr as
      # they are dropped.
      def debug = Native.hidden_get(Ossl, :debug) || false

      def debug=(value)
        Native.hidden_set(Ossl, :debug, value)
      end

      # ossl_make_error: an instance of `klass` whose message is `message`
      # followed by the reason of the newest error in OpenSSL's queue, and
      # whose #errors are the queue's entries, which it empties.
      def error(klass, message = nil)
        message = message.nil? ? "".b : message.b
        data, flags = Array.new(2) { Lib.buffer(8) }
        code = Lib.ERR_peek_last_error_all(nil, nil, nil, data, flags)
        errors = []
        unless code.zero?
          reason = Lib.ERR_reason_error_string(code)
          message << ": " unless message.empty?
          message << (reason || "(null)")
          text = Lib.pointer_at(data)
          message << " (#{Lib.string(text)})" if flags.unpack1("l") & Lib::ERR_TXT_STRING != 0 && !text.zero?
          collect_errors(errors)
        end
        exception = klass.new(message)
        exception.instance_variable_set(:@errors, errors)
        exception
      end

      # ossl_clear_error: empties the queue, writing each entry to stderr
      # when OpenSSL.debug is on.
      def clear_error = collect_errors(nil)

      # collect_errors_into.
      def collect_errors(into)
        debug = self.debug
        unless debug || into
          Lib.ERR_clear_error
          return
        end

        file, line, func, data, flags = Array.new(5) { Lib.buffer(8) }
        until (code = Lib.ERR_get_error_all(file, line, func, data, flags)).zero?
          lib = Lib.ERR_lib_error_string(code)
          reason = Lib.ERR_reason_error_string(code)
          function = Lib.pointer_at(func)
          entry = format("error:%08X:%s:%s:%s", code, lib, function.zero? ? "" : Lib.string(function), reason)
          if flags.unpack1("l") & Lib::ERR_TXT_STRING != 0
            text = Lib.pointer_at(data)
            entry << " (#{text.zero? ? "(null)" : Lib.string(text)})"
          end
          warn("error on stack: #{entry}") if debug
          into&.push(entry)
        end
      end

      # ossl_err_state_save: takes the error queue's entries out of it,
      # for #restore_errors to put back, so that Ruby code a callback runs
      # neither sees nor changes them.
      def save_errors
        if Lib.respond_to?(:OSSL_ERR_STATE_new)
          return nil if Lib.ERR_peek_error.zero?

          state = Lib.OSSL_ERR_STATE_new
          if state.zero?
            Lib.ERR_clear_error
            return nil
          end
          Lib.OSSL_ERR_STATE_save(state)
          return state
        end

        entries = []
        file, line, func, data, flags = Array.new(5) { Lib.buffer(8) }
        # The queue has 16 entries (err.h's ERR_NUM_ERRORS).
        while entries.size < 16
          code = Lib.ERR_get_error_all(file, line, func, data, flags)
          break if code.zero?

          names = [file, func].map { |name| Lib.pointer_at(name).then { |address| address.zero? ? nil : Lib.string(address) } }
          text = Lib.string(Lib.pointer_at(data)) if flags.unpack1("l") & Lib::ERR_TXT_STRING != 0 && !Lib.pointer_at(data).zero?
          entries << [code, names[0], line.unpack1("l"), names[1], text]
        end
        Lib.ERR_clear_error
        entries
      end

      # ossl_err_state_restore.
      def restore_errors(state)
        Lib.ERR_clear_error
        case state
        when Integer
          Lib.OSSL_ERR_STATE_restore(state)
          Lib.OSSL_ERR_STATE_free(state)
        when Array
          state.each do |code, file, line, func, text|
            Lib.ERR_new
            Lib.ERR_set_debug(file, line, func)
            Lib.ERR_set_error(Lib.ERR_GET_LIB(code), Lib.ERR_GET_REASON(code), nil)
            Lib.ERR_set_error_data(Lib.CRYPTO_strdup(text, "", 0), Lib::ERR_TXT_MALLOCED | Lib::ERR_TXT_STRING) if text
          end
        end
      end

      # ossl_cb_state_get and ossl_cb_state_set: what a callback raised
      # that the library call it ran under has yet to raise, where C keeps
      # the number of the jump, under the same name in the Fiber.
      def callback_state = Thread.current[:__ossl_cb_state__]

      def callback_state=(exception)
        Thread.current[:__ossl_cb_state__] = exception
      end

      # ossl_cb_state_begin.
      def callback_begin
        raise "BUG: ossl_cb_state_begin() called while jump is pending" if callback_state
      end

      # ossl_cb_state_end.
      def callback_end
        state = callback_state
        self.callback_state = nil if state
        state
      end

      # Runs `yield`, a library call that may run callbacks, and raises
      # what one of them raised once the library returns.
      def with_callbacks
        callback_begin
        answer = yield
        state = callback_end
        return answer if state.nil?

        clear_error
        raise state
      end

      # rb_check_frozen.
      def check_frozen(object)
        Primitive.zr_frozen_error(object) if object.frozen?
      end

      # ossl_want_uninitialized: `object` contains no struct of `type` yet,
      # and is not frozen.
      def want_uninitialized(object, type)
        raise TypeError, "#{object.class} already initialized" if type.held?(object)

        check_frozen(object)
      end

      # rb_warn: `message` at the program's line that called into the
      # extension, the frames of the port itself skipped as the C
      # extension has none.
      def warn(message)
        location = caller_locations.find { |frame| !Native.internal_path?(frame.path.to_s) }
        return Kernel.warn(message) if location.nil?

        Kernel.warn("#{location.path}:#{location.lineno}: warning: #{message}")
      end

      # OSSL_Check_Kind.
      def check_kind(object, klass)
        return if object.is_a?(klass)

        raise error(TypeError, "wrong argument (#{object.class})! (Expected kind of #{klass})")
      end

      # Check_Type(value, T_ARRAY).
      def check_array(value)
        raise TypeError, "wrong argument type #{conversion_name(value)} (expected Array)" unless value.is_a?(Array)
      end

      # An Integer that a C struct's ex_data or callback argument contains
      # in place of a Ruby object. #dereference gives the object back while
      # something else keeps it alive; 0 represents nil.
      def reference(object)
        return 0 if object.nil?

        id = next_id(:reference_id)
        static(:references) { ObjectSpace::WeakMap.new }[id] = object
        id
      end

      def dereference(id) = id.zero? ? nil : Native.hidden_get(Ossl, :references)&.[](id)

      # The DER an i2d function writes for `object`: its length first,
      # then its bytes, raising `klass` with `message` when either fails.
      def i2d(function, object, klass, message = nil)
        length = Lib.public_send(function, object, nil)
        raise error(klass, message) if length <= 0

        out = Lib.buffer(length)
        cursor = [Native.address(out)].pack("J")
        raise error(klass, message) if Lib.public_send(function, object, cursor) <= 0

        out.byteslice(0, cursor.unpack1("J") - Native.address(out))
      end

      # The struct a d2i function decodes from `der`, or 0.
      def d2i(function, der) = Lib.public_send(function, nil, [Native.address(der)].pack("J"), der.bytesize)

      # What `yield` writes into a new memory BIO, raising `klass` with
      # `message` when it returns false or 0.
      def bio_output(klass, message = nil)
        bio = Lib.BIO_new(Lib.BIO_s_mem)
        raise error(klass, message) if bio.zero?

        written = yield(bio)
        if written == false || written == 0
          Lib.BIO_free(bio)
          raise error(klass, message)
        end
        membio2str(bio)
      end

      # StringValue.
      def string_value(value)
        return value if value.is_a?(String)

        converted = String.try_convert(value)
        raise TypeError, no_implicit_conversion(value, "String") if converted.nil?

        converted
      end

      # StringValueCStr.
      def cstring_value(value)
        value = string_value(value)
        raise ArgumentError, "string contains null byte" if value.include?("\0")

        value
      end

      # NUM2LONG.
      def long(value)
        case value
        when Integer
          raise RangeError, "bignum too big to convert into 'long'" unless value.between?(-1 << 63, (1 << 63) - 1)

          value
        when Float
          raise RangeError, "float #{format("%-.10g", value)} out of range of integer" unless value >= -(1 << 63) && value < (1 << 63)

          value.truncate
        when nil then raise TypeError, no_implicit_conversion(value, "Integer")
        else long(integer(value))
        end
      end

      # NUM2INT.
      def int(value)
        number = long(value)
        raise RangeError, "integer #{number} too big to convert to 'int'" if number > 0x7fff_ffff
        raise RangeError, "integer #{number} too small to convert to 'int'" if number < -0x8000_0000

        number
      end

      # An optional int argument: 0 when nil.
      def optional_int(value) = value.nil? ? 0 : int(value)

      # NUM2UINT: an int's range, and an unsigned int's.
      def uint(value)
        number = long(value)
        raise RangeError, "integer #{number} too big to convert to 'unsigned int'" if number > 0xffff_ffff
        raise RangeError, "integer #{number} too small to convert to 'unsigned int'" if number < -0x8000_0000

        number & 0xffff_ffff
      end

      # NUM2ULONG, which NUM2UINT64T is on a 64-bit machine: from -2**63,
      # which C reads as unsigned, up to 2**64 - 1.
      def uint64(value)
        case value
        when Integer
          raise RangeError, "bignum too big to convert into 'unsigned long'" if value >= 1 << 64
          raise RangeError, "bignum out of range of unsigned long" if value < -(1 << 63)

          value & Lib::WORD_MASK
        when Float
          raise RangeError, "float #{format("%-.10g", value)} out of range of integer" unless value > -(1 << 63) - 1 && value < (1 << 64)

          value.truncate & Lib::WORD_MASK
        when nil then raise TypeError, no_implicit_conversion(value, "Integer")
        else uint64(integer(value))
        end
      end
      alias ulong uint64

      # NUM2DBL.
      def double(value)
        case value
        when Float then value
        when Integer, Rational then value.to_f
        when nil, true, false, Symbol, String then raise TypeError, no_implicit_conversion(value, "Float")
        else Float(value)
        end
      end

      # rb_to_int: an Integer through to_int, or a TypeError.
      def integer(value)
        raise TypeError, no_implicit_conversion(value, "Integer") unless value.respond_to?(:to_int, true) && !(value == true || value == false)

        converted = value.__send__(:to_int)
        raise TypeError, cant_convert_gives(value, "Integer", :to_int, converted) unless converted.is_a?(Integer)

        converted
      end

      # rb_get_kwargs with every keyword required: the values of `names`
      # in `options`, raising as ruby does for one missing or one unknown.
      def keywords(options, *names)
        missing = names.reject { |name| options.key?(name) }
        raise ArgumentError, "missing keyword#{"s" if missing.size > 1}: #{missing.map(&:inspect).join(", ")}" unless missing.empty?

        unknown = options.keys - names
        raise ArgumentError, "unknown keyword#{"s" if unknown.size > 1}: #{unknown.map(&:inspect).join(", ")}" unless unknown.empty?

        options.values_at(*names)
      end

      # ossl_to_der.
      def to_der(object) = string_value(object.to_der)

      # ossl_to_der_if_possible.
      def to_der_if_possible(object) = object.respond_to?(:to_der) ? to_der(object) : object

      # ossl_pem_passwd_value.
      def pem_password_value(password)
        return nil if password.nil?

        password = string_value(password)
        raise error(OpenSSLError, "password must not be longer than #{Lib::PEM_BUFSIZE} bytes") if password.bytesize > Lib::PEM_BUFSIZE

        password
      end

      # Runs `yield` with `password` and `block` where PEM_PASSWORD_CB
      # finds them: the Integer to pass as the callback's data argument.
      def with_password(password, block)
        passwords = static(:passwords) { {} }
        id = next_id(:password_id)
        passwords[id] = [password, block]
        yield id
      ensure
        passwords&.delete(id)
      end

      # ossl_pem_passwd_cb: the password in `with_password`, or its block's
      # return value, copied into OpenSSL's buffer; -1 when there is none.
      def pem_password(buffer, max_length, flag, id)
        password, block = Native.hidden_get(Ossl, :passwords)&.fetch(id, nil)
        unless password.nil?
          return -1 unless password.is_a?(String) && password.bytesize <= max_length

          Lib.write(buffer, password)
          return password.bytesize
        end
        return Lib.PEM_def_callback(buffer, max_length, flag, nil) if block.nil?

        loop do
          password = begin
            given = block.call(flag != 0)
            given.nil? ? nil : string_value(given)
          rescue Exception
            return -1
          end
          return -1 if password.nil?

          if password.bytesize > max_length
            warn "password must not be longer than #{max_length} bytes" if $VERBOSE
            next
          end
          Lib.write(buffer, password)
          return password.bytesize
        end
      end
    end

    PEM_PASSWORD_CB = Lib.callback { |buffer, size, flag, data| pem_password(buffer, size, flag, data) }

    # A C object a Ruby object owns: freed by `free`, a Lib function's
    # name or a Proc, once the collector takes this handle. The handle is
    # a separate object so that a copy of the Ruby object, which shares
    # it until initialize_copy sets its own, never frees it twice.
    # (A reader method and not attr_reader, as throughout the port: in
    # zr an attr_* method of the runtime's own files reads a hidden field.)
    class Handle
      def address = @address

      def initialize(address, free)
        @address = address
        ObjectSpace.define_finalizer(self, Handle.release(free, address)) if free
      end

      def self.release(free, address)
        free.is_a?(Proc) ? proc { free.(address) } : proc { Lib.public_send(free, address) }
      end

      # The address, which the handle does not free after this: the
      # library took the struct over, or freed it itself.
      def take
        ObjectSpace.undefine_finalizer(self)
        @address
      end
    end

    # A C struct type that the port wraps, as an rb_data_type_t describes
    # one. `name` shows in a TypeError. `klass` is the class whose
    # instances contain one. `free` frees it. The Get macro raises an error
    # for an object that contains none. `alloc` is the allocator that makes
    # one with the object, where the C extension's allocation function
    # does; it gets the object when it takes an argument. `create` makes
    # one where only `initialize` does (#create): the object is empty
    # until then.
    class DataType
      def name = @name

      # A type is frozen-shareable only where ossl's sets
      # RUBY_TYPED_FROZEN_SHAREABLE (BN and Config).
      def initialize(name, klass, free, missing = nil, alloc: nil, create: nil, shareable: false)
        Ractor.send(:data_class!, klass) unless shareable
        @name = name
        @klass = klass
        @free = free
        @missing = missing
        @alloc = alloc
        @create = create
        # A type is a C constant in ossl, so every Ractor reads it: the
        # whole of it, its procs too, is shareable.
        Ractor.make_shareable(self)
      end

      # Whether `object` contains a struct, with none made for it.
      def held?(object)
        check(object)
        !Native.hidden_get(object, :data).nil?
      end

      # A new struct that no object owns yet.
      def make = @create.call

      # A new struct in `object`, as its initialize makes one.
      def create(object)
        set(object, @create.call)
        object
      end

      # TypedData_Get_Struct: the address in `object`, or nil when
      # nothing set one yet; a TypeError for an object of another type.
      def get(object)
        check(object)
        handle = Native.hidden_get(object, :data)
        return handle.address if handle
        return nil unless @alloc

        set(object, @alloc.arity == 1 ? @alloc.call(object) : @alloc.call)
      end

      # The Get macro: #get, raising when nothing is set.
      def fetch(object)
        get(object) || raise(*@missing)
      end

      # RTYPEDDATA_DATA(object) = address: `object` owns the struct from
      # here, and frees it once it is collected.
      def set(object, address)
        Native.hidden_set(object, :data, address.nil? || address.zero? ? nil : Handle.new(address, @free))
        address
      end

      # The address in `object`, which the object stops owning, for a
      # library call that frees or replaces the struct. The object
      # contains nothing until #set.
      def take(object)
        check(object)
        handle = Native.hidden_get(object, :data)
        Native.hidden_set(object, :data, nil)
        handle&.take
      end

      # The object contains `address` but does not own it: a struct that
      # the library lends for the length of a callback.
      def borrow(object, address)
        Native.hidden_set(object, :data, Handle.new(address, nil))
        object
      end

      # TypedData_Wrap_Struct: a new instance of `klass` owning `address`.
      def wrap(klass, address)
        object = Native.allocate(klass)
        set(object, address)
        object
      end

      # A copy begins as allocate leaves an object: the handle it took
      # from `original` stays the original's.
      def unshare(copy, original)
        Native.hidden_set(copy, :data, nil) if Native.hidden_get(copy, :data).equal?(Native.hidden_get(original, :data))
      end

      def check(object)
        return if object.is_a?(@klass)

        raise TypeError, "wrong argument type #{conversion_name(object)} (expected #{@name})"
      end
    end

    class << self
      # What a C iteration hands its callback, in its order: `yield` runs
      # the iteration with COLLECT_CB and the data argument to give it.
      # OBJ_NAME_do_all_sorted, OSSL_PROVIDER_do_all and lh_doall_arg all
      # call back with the item first and the data argument second.
      def collect
        collections = static(:collections) { {} }
        id = next_id(:collection_id)
        collections[id] = items = []
        yield COLLECT_CB, id
        items
      ensure
        collections&.delete(id)
      end

      def collected(item, id)
        Native.hidden_get(Ossl, :collections)[id] << item
        1
      end

      # The names OBJ_NAME_do_all_sorted lists for `type`, in its order.
      def names(type)
        objects = collect { |callback, id| Lib.OBJ_NAME_do_all_sorted(type, callback, id) }
        # OBJ_NAME: int type, int alias, const char *name, const char *data.
        objects.map { |object| Lib.string(Lib.read_pointer(object + 8)) }
      end
    end

    COLLECT_CB = Lib.callback { |item, id| collected(item, id) }
  end
  private_constant :Ossl
end
